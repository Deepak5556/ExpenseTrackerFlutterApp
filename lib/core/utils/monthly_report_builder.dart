import '../../features/data/expense_data_provider.dart';
import '../../models/expense_allocation_model.dart';
import '../../models/expense_category.dart';
import '../../models/expense_transaction.dart';
import '../../models/person_model.dart';
import '../../models/settlement_model.dart';
import 'finance_calculator.dart';
import 'financial_summary.dart';
import 'sharing_calculator.dart';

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

class MonthlyPdfDaySummary {
  const MonthlyPdfDaySummary({
    required this.day,
    required this.expenseMinor,
    required this.incomeMinor,
    required this.transactionCount,
  });

  final int day;
  final int expenseMinor;
  final int incomeMinor;
  final int transactionCount;
}

class MonthlyPdfBudgetRow {
  const MonthlyPdfBudgetRow({
    required this.categoryName,
    required this.isFixed,
    required this.budgetMinor,
    required this.actualMinor,
    required this.differenceMinor,
    required this.utilizationPercent,
    required this.status,
  });

  final String categoryName;
  final bool isFixed;
  final int budgetMinor;
  final int actualMinor;
  final int differenceMinor;
  final double? utilizationPercent;
  final String status;
}

class MonthlyPdfBillItem {
  const MonthlyPdfBillItem({
    required this.name,
    required this.dueDate,
    required this.amountMinor,
    required this.status,
  });

  final String name;
  final DateTime dueDate;
  final int amountMinor;
  final String status;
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
    this.fixedExpensesMinor = 0,
    this.variableExpensesMinor = 0,
    this.totalPaymentsMinor = 0,
    this.dailyActivity = const <int, MonthlyPdfDaySummary>{},
    this.highestSpendDay,
    this.budgetRows = const <MonthlyPdfBudgetRow>[],
    this.upcomingBills = const <MonthlyPdfBillItem>[],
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
  final int fixedExpensesMinor;
  final int variableExpensesMinor;
  final int totalPaymentsMinor;
  final Map<int, MonthlyPdfDaySummary> dailyActivity;
  final int? highestSpendDay;
  final List<MonthlyPdfBudgetRow> budgetRows;
  final List<MonthlyPdfBillItem> upcomingBills;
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
          people: data.people,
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

    final int fixedMinor = _computeFixedExpenses(monthTransactions);
    final int variableMinor = (summary.expensesMinor - fixedMinor) < 0
        ? 0
        : (summary.expensesMinor - fixedMinor);

    final int settlementsInMonthMinor = data.settlements
        .where(
          (SettlementModel s) =>
              s.settlementDate.year == year && s.settlementDate.month == month,
        )
        .fold<int>(0, (int acc, SettlementModel s) => acc + s.amountMinor);

    final (Map<int, MonthlyPdfDaySummary> dailyActivity, int? highestSpendDay) =
        _buildDailyActivity(monthTransactions);

    final List<MonthlyPdfBudgetRow> budgetRows = _buildBudgetRows(
      year: year,
      month: month,
      categories: data.categories,
      budgets: data.budgets,
      expenseBreakdown: expenseBreakdown,
    );

    final List<MonthlyPdfBillItem> upcomingBills = _buildUpcomingBills(
      data: data,
      monthTransactions: monthTransactions,
    );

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
      fixedExpensesMinor: fixedMinor,
      variableExpensesMinor: variableMinor,
      totalPaymentsMinor: settlementsInMonthMinor,
      dailyActivity: dailyActivity,
      highestSpendDay: highestSpendDay,
      budgetRows: budgetRows,
      upcomingBills: upcomingBills,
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

  static bool isFixedExpenseCategory(String categoryId, String categoryName) {
    final String hay =
        '${categoryId.toLowerCase()} ${categoryName.toLowerCase()}';
    const List<String> fixedKeywords = <String>[
      'rent',
      'bill',
      'utilit',
      'insur',
      'subscri',
      'education',
      'tuition',
      'emi',
      'loan',
      'mortgage',
      'internet',
      'broadband',
      'phone',
      'maintenance',
    ];
    return fixedKeywords.any(hay.contains);
  }

  static int _computeFixedExpenses(List<ExpenseTransaction> transactions) {
    int total = 0;
    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.expense) continue;
      if (isFixedExpenseCategory(tx.categoryId, tx.categoryName)) {
        total += tx.amountMinor;
      }
    }
    return total;
  }

  static (Map<int, MonthlyPdfDaySummary>, int?) _buildDailyActivity(
    List<ExpenseTransaction> transactions,
  ) {
    final Map<int, ({int expense, int income, int count})> acc =
        <int, ({int expense, int income, int count})>{};
    for (final ExpenseTransaction tx in transactions) {
      final int day = tx.occurredAt.day;
      final prev = acc[day] ?? (expense: 0, income: 0, count: 0);
      acc[day] = (
        expense:
            prev.expense +
            (tx.type == TransactionType.expense ? tx.amountMinor : 0),
        income:
            prev.income +
            (tx.type == TransactionType.income ? tx.amountMinor : 0),
        count: prev.count + 1,
      );
    }
    int? topDay;
    int topSpend = 0;
    final Map<int, MonthlyPdfDaySummary> out = <int, MonthlyPdfDaySummary>{};
    for (final MapEntry<int, ({int expense, int income, int count})> e
        in acc.entries) {
      out[e.key] = MonthlyPdfDaySummary(
        day: e.key,
        expenseMinor: e.value.expense,
        incomeMinor: e.value.income,
        transactionCount: e.value.count,
      );
      if (e.value.expense > topSpend) {
        topSpend = e.value.expense;
        topDay = e.key;
      }
    }
    return (out, topDay);
  }

  static List<MonthlyPdfBudgetRow> _buildBudgetRows({
    required int year,
    required int month,
    required List<ExpenseCategory> categories,
    required Map<String, int> budgets,
    required List<CategorySpendSummary> expenseBreakdown,
  }) {
    final String monthKey =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    final Map<String, int> actualById = <String, int>{
      for (final CategorySpendSummary c in expenseBreakdown)
        c.categoryId: c.amountMinor,
    };
    final Map<String, CategorySpendSummary> spendMetaById =
        <String, CategorySpendSummary>{
          for (final CategorySpendSummary c in expenseBreakdown)
            c.categoryId: c,
        };
    final Map<String, ExpenseCategory> catById = <String, ExpenseCategory>{
      for (final ExpenseCategory c in categories)
        if (c.type.toLowerCase() == 'expense') c.id: c,
    };

    final Set<String> allIds = <String>{...actualById.keys};
    for (final ExpenseCategory c in catById.values) {
      final int perMonth = budgets['$monthKey|${c.id}'] ?? 0;
      if (perMonth > 0 || c.monthlyBudgetMinor > 0) {
        allIds.add(c.id);
      }
    }

    final List<MonthlyPdfBudgetRow> rows = <MonthlyPdfBudgetRow>[];
    for (final String id in allIds) {
      final ExpenseCategory? cat = catById[id];
      final CategorySpendSummary? spend = spendMetaById[id];
      final String name = cat?.name ?? spend?.categoryName ?? 'Other';
      final int monthBudget = budgets['$monthKey|$id'] ?? 0;
      final int budgetMinor = monthBudget > 0
          ? monthBudget
          : (cat?.monthlyBudgetMinor ?? 0);
      final int actualMinor = actualById[id] ?? 0;
      if (budgetMinor == 0 && actualMinor == 0) continue;

      final bool isFixed = isFixedExpenseCategory(id, name);
      final int diffMinor = budgetMinor - actualMinor;
      final double? pct = budgetMinor > 0
          ? (actualMinor * 100.0) / budgetMinor
          : null;
      final String status;
      if (budgetMinor <= 0) {
        status = 'No Budget Set';
      } else if (actualMinor > budgetMinor) {
        status = 'Over Budget';
      } else if (actualMinor >= (budgetMinor * 0.75)) {
        status = 'On Track';
      } else {
        status = 'Under Budget';
      }

      rows.add(
        MonthlyPdfBudgetRow(
          categoryName: name,
          isFixed: isFixed,
          budgetMinor: budgetMinor,
          actualMinor: actualMinor,
          differenceMinor: diffMinor,
          utilizationPercent: pct,
          status: status,
        ),
      );
    }

    rows.sort((MonthlyPdfBudgetRow a, MonthlyPdfBudgetRow b) {
      final int cmp = b.actualMinor.compareTo(a.actualMinor);
      if (cmp != 0) return cmp;
      return b.budgetMinor.compareTo(a.budgetMinor);
    });
    return rows;
  }

  static List<MonthlyPdfBillItem> _buildUpcomingBills({
    required ExpenseDataState data,
    required List<ExpenseTransaction> monthTransactions,
  }) {
    if (data.allocations.isEmpty) return const <MonthlyPdfBillItem>[];
    final Map<String, ExpenseTransaction> txById = <String, ExpenseTransaction>{
      for (final ExpenseTransaction tx in monthTransactions) tx.id: tx,
    };
    final Map<String, PersonModel> peopleById = <String, PersonModel>{
      for (final PersonModel p in data.people) p.id: p,
    };

    final List<MonthlyPdfBillItem> bills = <MonthlyPdfBillItem>[];
    for (final ExpenseAllocationModel alloc in data.allocations) {
      if (alloc.remainingMinor <= 0) continue;
      final ExpenseTransaction? tx = txById[alloc.transactionId];
      if (tx == null) continue;
      final String payerId = tx.paidById.trim().isNotEmpty
          ? tx.paidById.trim()
          : PersonModel.selfId;
      if (alloc.personId == payerId) continue;

      final String personName =
          peopleById[alloc.personId]?.name ??
          (alloc.personId == PersonModel.selfId ? 'Me' : alloc.personId);
      final bool youOwe = alloc.personId == PersonModel.selfId;
      final String label = youOwe
          ? '${tx.title} (Pay to ${tx.paidBy})'
          : '${tx.title} (Due from $personName)';
      final String status =
          alloc.paymentStatus == AllocationPaymentStatus.partiallyPaid
          ? 'Due Soon'
          : 'Upcoming';
      bills.add(
        MonthlyPdfBillItem(
          name: label,
          dueDate: tx.occurredAt,
          amountMinor: alloc.remainingMinor,
          status: status,
        ),
      );
    }
    return bills;
  }

  static List<CategorySpendSummary> _buildIncomeSourceBreakdown({
    required List<ExpenseTransaction> transactions,
    required List<PersonModel> people,
    required MonthlyFinancialSummary summary,
  }) {
    final Map<String, int> totals = <String, int>{};
    final Map<String, int> counts = <String, int>{};
    final Map<String, String> labels = <String, String>{};

    for (final ExpenseTransaction tx in transactions) {
      if (tx.type != TransactionType.income) continue;
      final String byId = tx.incomeById.trim();
      final String rawFrom = tx.incomeFrom.trim();
      final String label = byId.isNotEmpty
          ? SharingCalculator.displayNameForId(
              personId: byId,
              people: people,
              fallbackName: rawFrom,
            )
          : (rawFrom.isNotEmpty
                ? rawFrom
                : (tx.categoryName.trim().isNotEmpty
                      ? tx.categoryName.trim()
                      : 'Unspecified source'));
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
