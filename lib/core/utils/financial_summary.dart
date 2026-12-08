import '../../models/expense_transaction.dart';

enum BudgetThresholdLevel { none, normal, warning, exceeded }

class BudgetGoalProgress {
  const BudgetGoalProgress({
    required this.budgetMinor,
    required this.spentMinor,
    required this.ratio,
    required this.level,
  });

  final int budgetMinor;
  final int spentMinor;
  final double ratio;
  final BudgetThresholdLevel level;

  int get remainingMinor => budgetMinor - spentMinor;
  int get percent => (ratio * 100).round();
}

class MonthlyFinancialSummary {
  const MonthlyFinancialSummary({
    required this.expensesMinor,
    required this.expenseCount,
    required this.effectiveSalaryMinor,
    required this.loggedSalaryMinor,
    required this.extraIncomeMinor,
    required this.totalIncomeMinor,
    required this.remainingBalanceMinor,
    required this.savingsRatePercent,
    required this.salaryOverriddenByTransaction,
  });

  final int expensesMinor;
  final int expenseCount;
  final int effectiveSalaryMinor;
  final int loggedSalaryMinor;
  final int extraIncomeMinor;
  final int totalIncomeMinor;
  final int remainingBalanceMinor;
  final int savingsRatePercent;
  final bool salaryOverriddenByTransaction;
}

/// Computes monthly KPIs applying the Prompt 0A salary-override and setupMonth
/// rules consistently across Dashboard and Analytics.
MonthlyFinancialSummary computeMonthlySummary({
  required List<ExpenseTransaction> transactions,
  required DateTime targetMonth,
  required int salarySettingMinor,
  String setupMonth = '',
}) {
  final List<ExpenseTransaction> monthItems = transactions
      .where(
        (ExpenseTransaction item) =>
            item.occurredAt.year == targetMonth.year &&
            item.occurredAt.month == targetMonth.month,
      )
      .toList(growable: false);

  int expensesMinor = 0;
  int expenseCount = 0;
  int loggedSalaryMinor = 0;
  int extraIncomeMinor = 0;

  for (final ExpenseTransaction item in monthItems) {
    if (item.type == TransactionType.expense) {
      expensesMinor += item.amountMinor;
      expenseCount++;
    } else {
      final String catId = item.categoryId.trim().toLowerCase();
      final String catName = item.categoryName.trim().toLowerCase();
      final bool isSalaryCategory =
          catId == 'salary' || catId == 'cat-salary' || catName == 'salary';
      if (isSalaryCategory) {
        loggedSalaryMinor += item.amountMinor;
      } else {
        extraIncomeMinor += item.amountMinor;
      }
    }
  }

  final bool settingApplies = _salaryAppliesForMonth(
    targetMonth: targetMonth,
    setupMonth: setupMonth,
  );
  final int applicableSetting = settingApplies ? salarySettingMinor : 0;
  final bool overridden = loggedSalaryMinor > 0;
  final int effectiveSalaryMinor = overridden
      ? loggedSalaryMinor
      : applicableSetting;
  final int totalIncomeMinor = effectiveSalaryMinor + extraIncomeMinor;
  final int remainingBalanceMinor = totalIncomeMinor - expensesMinor;
  final int savingsRatePercent = totalIncomeMinor <= 0
      ? 0
      : ((remainingBalanceMinor / totalIncomeMinor) * 100)
            .clamp(0, 100)
            .round();

  return MonthlyFinancialSummary(
    expensesMinor: expensesMinor,
    expenseCount: expenseCount,
    effectiveSalaryMinor: effectiveSalaryMinor,
    loggedSalaryMinor: loggedSalaryMinor,
    extraIncomeMinor: extraIncomeMinor,
    totalIncomeMinor: totalIncomeMinor,
    remainingBalanceMinor: remainingBalanceMinor,
    savingsRatePercent: savingsRatePercent,
    salaryOverriddenByTransaction: overridden,
  );
}

bool _salaryAppliesForMonth({
  required DateTime targetMonth,
  required String setupMonth,
}) {
  final String trimmed = setupMonth.trim();
  if (trimmed.isEmpty) return true;
  final List<String> parts = trimmed.split('-');
  if (parts.length != 2) return true;
  final int? setupYear = int.tryParse(parts[0]);
  final int? setupMonthNum = int.tryParse(parts[1]);
  if (setupYear == null || setupMonthNum == null) return true;
  final int targetKey = targetMonth.year * 12 + targetMonth.month;
  final int setupKey = setupYear * 12 + setupMonthNum;
  return targetKey >= setupKey;
}

/// Evaluates spending progress against a monthly budget goal:
/// - `< 80%`: normal
/// - `80%..99%`: warning tint
/// - `>= 100%`: red exceeded
BudgetGoalProgress evaluateBudgetGoal({
  required int spentMinor,
  required int monthlyBudgetMinor,
}) {
  if (monthlyBudgetMinor <= 0) {
    return BudgetGoalProgress(
      budgetMinor: 0,
      spentMinor: spentMinor,
      ratio: 0,
      level: BudgetThresholdLevel.none,
    );
  }
  final double ratio = spentMinor / monthlyBudgetMinor;
  final BudgetThresholdLevel level;
  if (ratio >= 1.0) {
    level = BudgetThresholdLevel.exceeded;
  } else if (ratio >= 0.8) {
    level = BudgetThresholdLevel.warning;
  } else {
    level = BudgetThresholdLevel.normal;
  }
  return BudgetGoalProgress(
    budgetMinor: monthlyBudgetMinor,
    spentMinor: spentMinor,
    ratio: ratio,
    level: level,
  );
}
