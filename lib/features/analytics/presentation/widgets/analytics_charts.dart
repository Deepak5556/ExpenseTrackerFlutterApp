import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_design_tokens.dart';
import '../../../../core/utils/category_visuals.dart';
import '../../../../core/utils/finance_calculator.dart';
import '../../../../core/utils/money_formatter.dart';
import '../../../../core/utils/text_capitalizer.dart';
import '../../../../core/widgets/design_system_widgets.dart';

const Duration kChartAnimDuration = Duration(milliseconds: 350);

/// Hero gradient monthly Jan-Dec bar chart displayed inside the Ember top canvas.
class GradientMonthlyBarChart extends StatelessWidget {
  const GradientMonthlyBarChart({
    required this.points,
    required this.selectedMonth,
    required this.currency,
    required this.shortMonthLabels,
    required this.onSelectMonth,
    super.key,
  });

  final List<MonthlySpendPoint> points;
  final int selectedMonth;
  final String currency;
  final bool shortMonthLabels;
  final ValueChanged<int> onSelectMonth;

  @override
  Widget build(BuildContext context) {
    final bool hasAnySpend = points.any(
      (MonthlySpendPoint p) => p.expensesMinor > 0,
    );
    final double maxY = FinanceCalculator.safeChartMaxY(
      points.map((MonthlySpendPoint p) => p.expensesMinor / 100.0),
      fallback: 100,
    );

    return Semantics(
      label:
          'Monthly spending bar chart from January to December. Selected month ${FinanceCalculator.monthAxisLabel(selectedMonth)}.',
      child: RepaintBoundary(
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            SizedBox(
              height: 152,
              child: BarChart(
                BarChartData(
                  minY: 0,
                  maxY: maxY,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  alignment: BarChartAlignment.spaceBetween,
                  barTouchData: BarTouchData(
                    enabled: true,
                    handleBuiltInTouches: true,
                    touchCallback:
                        (FlTouchEvent event, BarTouchResponse? response) {
                          if (!event.isInterestedForInteractions) return;
                          final int? idx = response?.spot?.touchedBarGroupIndex;
                          if (idx != null && idx >= 0 && idx < 12) {
                            onSelectMonth(idx + 1);
                          }
                        },
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) => const Color(0xFF2B120C),
                      getTooltipItem:
                          (
                            BarChartGroupData group,
                            int groupIndex,
                            BarChartRodData rod,
                            int rodIndex,
                          ) {
                            final MonthlySpendPoint pt = points[group.x];
                            final String label =
                                FinanceCalculator.monthAxisLabel(pt.month);
                            return BarTooltipItem(
                              '$label\n${formatMoney(pt.expensesMinor, currency: currency)}',
                              const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            );
                          },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          final int month = value.toInt() + 1;
                          if (month < 1 || month > 12) {
                            return const SizedBox.shrink();
                          }
                          final bool isSelected = month == selectedMonth;
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              FinanceCalculator.monthAxisLabel(
                                month,
                                shortLetters: shortMonthLabels,
                              ),
                              style: TextStyle(
                                fontSize: shortMonthLabels ? 10 : 11,
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xB8FFFFFF),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: <BarChartGroupData>[
                    for (int i = 0; i < points.length; i++)
                      BarChartGroupData(
                        x: i,
                        barRods: <BarChartRodData>[
                          BarChartRodData(
                            toY: points[i].expensesMinor / 100.0,
                            color: points[i].month == selectedMonth
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.20),
                            width: shortMonthLabels ? 10 : 14,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                            ),
                            backDrawRodData: BackgroundBarChartRodData(
                              show: true,
                              toY: maxY,
                              color: Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : kChartAnimDuration,
                curve: Curves.easeOutCubic,
              ),
            ),
            if (!hasAnySpend)
              IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    'No spending recorded for this year',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Comparison delta pill below the gradient bar chart (`12% less spent vs Oct`).
class SpendingDeltaPill extends StatelessWidget {
  const SpendingDeltaPill({required this.delta, super.key});

  final PeriodComparisonDelta delta;

  @override
  Widget build(BuildContext context) {
    if (!delta.hasPreviousData) {
      return const SizedBox.shrink();
    }

    final bool lower = delta.isLower;
    final bool higher = delta.isHigher;
    final Color arrowBg = lower
        ? const Color(0xFFDCFCE7)
        : higher
        ? const Color(0xFFFEE2E2)
        : const Color(0x28FFFFFF);
    final Color arrowFg = lower
        ? AppColors.income
        : higher
        ? const Color(0xFFDC2626)
        : Colors.white;
    final IconData icon = lower
        ? Icons.arrow_downward_rounded
        : higher
        ? Icons.arrow_upward_rounded
        : Icons.horizontal_rule_rounded;

    final String label = lower
        ? '${delta.roundedPercent}% less spent vs ${delta.previousLabel}'
        : higher
        ? '${delta.roundedPercent}% more spent vs ${delta.previousLabel}'
        : 'Same spent as ${delta.previousLabel}';

    return Container(
      key: const Key('analytics-delta-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(color: arrowBg, shape: BoxShape.circle),
            child: Icon(icon, size: 13, color: arrowFg),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Side-by-side category highlight card (Highest expense / Frequent spend).
class CategoryHighlightCard extends StatelessWidget {
  const CategoryHighlightCard({
    required this.title,
    required this.summary,
    required this.currency,
    required this.emptyText,
    this.emphasizeCount = false,
    super.key,
  });

  final String title;
  final CategorySpendSummary? summary;
  final String currency;
  final String emptyText;
  final bool emphasizeCount;

  @override
  Widget build(BuildContext context) {
    final CategorySpendSummary? item = summary;
    final CategoryVisual? visual = item == null
        ? null
        : CategoryVisuals.forCategory(name: item.categoryName, type: 'expense');

    return SurfaceCard(
      padding: const EdgeInsets.all(AppSpacing.x3),
      child: item == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: context.appColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  emptyText,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: context.appColors.labels),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: context.appColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.x2),
                Row(
                  children: <Widget>[
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: visual!.background,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        visual.icon,
                        size: 18,
                        color: visual.foreground,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.x2),
                    Expanded(
                      child: Text(
                        TextCapitalizer.label(item.categoryName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  emphasizeCount
                      ? '${item.transactionCount} transaction${item.transactionCount == 1 ? '' : 's'}'
                      : formatMoney(item.amountMinor, currency: currency),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: context.appColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  emphasizeCount
                      ? formatMoney(item.amountMinor, currency: currency)
                      : '${item.transactionCount} transaction${item.transactionCount == 1 ? '' : 's'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: context.appColors.textSecondary),
                ),
              ],
            ),
    );
  }
}

/// Grouped bar chart comparing monthly Income vs Expenses.
class IncomeVsExpensesCard extends StatelessWidget {
  const IncomeVsExpensesCard({
    required this.points,
    required this.currency,
    required this.shortMonthLabels,
    super.key,
  });

  final List<MonthlySpendPoint> points;
  final String currency;
  final bool shortMonthLabels;

  @override
  Widget build(BuildContext context) {
    final bool hasData = points.any(
      (MonthlySpendPoint p) => p.expensesMinor > 0 || p.incomeMinor > 0,
    );
    final double maxY = FinanceCalculator.safeChartMaxY(<double>[
      for (final MonthlySpendPoint p in points) ...<double>[
        p.expensesMinor / 100.0,
        p.incomeMinor / 100.0,
      ],
    ], fallback: 100);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Income vs Expenses',
            subtitle: 'Monthly grouped totals for the selected year',
            leading: Icon(
              Icons.bar_chart_rounded,
              color: context.appColors.brandStart,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          if (!hasData)
            const _ChartEmptyState(
              icon: Icons.bar_chart_rounded,
              message: 'No income or expense entries recorded for this year.',
            )
          else ...<Widget>[
            Semantics(
              label: 'Grouped bar chart comparing monthly income and expenses from January to December.',
              child: RepaintBoundary(
                child: SizedBox(
                  height: 205,
                  child: BarChart(
                    BarChartData(
                      minY: 0,
                      maxY: maxY,
                      gridData: const FlGridData(
                        show: true,
                        drawVerticalLine: false,
                      ),
                      borderData: FlBorderData(show: false),
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) =>
                              Theme.of(context).brightness == Brightness.dark
                              ? context.appColors.mutedSurface
                              : context.appColors.textPrimary,
                          getTooltipItem:
                              (
                                BarChartGroupData group,
                                int groupIndex,
                                BarChartRodData rod,
                                int rodIndex,
                              ) {
                                final MonthlySpendPoint pt = points[group.x];
                                final String label =
                                    FinanceCalculator.monthAxisLabel(pt.month);
                                final bool isExpense = rodIndex == 0;
                                final int amount = isExpense
                                    ? pt.expensesMinor
                                    : pt.incomeMinor;
                                return BarTooltipItem(
                                  '$label · ${isExpense ? 'Expenses' : 'Income'}\n${formatMoney(amount, currency: currency)}',
                                  const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                );
                              },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            getTitlesWidget: (double value, TitleMeta meta) {
                              final int idx = value.toInt();
                              if (idx < 0 || idx >= points.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                child: Text(
                                  FinanceCalculator.monthAxisLabel(
                                    points[idx].month,
                                    shortLetters: shortMonthLabels,
                                  ),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: <BarChartGroupData>[
                        for (int i = 0; i < points.length; i++)
                          BarChartGroupData(
                            x: i,
                            barsSpace: 3,
                            barRods: <BarChartRodData>[
                              BarChartRodData(
                                toY: points[i].expensesMinor / 100.0,
                                color: context.appColors.brandStart,
                                width: shortMonthLabels ? 5 : 7,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                              BarChartRodData(
                                toY: points[i].incomeMinor / 100.0,
                                color: context.appColors.income,
                                width: shortMonthLabels ? 5 : 7,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : kChartAnimDuration,
                    curve: Curves.easeOutCubic,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _ChartLegendDot(
                  color: context.appColors.brandStart,
                  label: 'Expenses',
                ),
                const SizedBox(width: AppSpacing.x4),
                _ChartLegendDot(
                  color: context.appColors.income,
                  label: 'Income',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Line chart showing monthly savings rate (%) trend.
class SavingsTrendCard extends StatelessWidget {
  const SavingsTrendCard({
    required this.points,
    required this.currency,
    required this.shortMonthLabels,
    super.key,
  });

  final List<MonthlySpendPoint> points;
  final String currency;
  final bool shortMonthLabels;

  @override
  Widget build(BuildContext context) {
    final bool hasData = points.any(
      (MonthlySpendPoint p) => p.incomeMinor > 0 || p.expensesMinor > 0,
    );

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Savings trend',
            subtitle: 'Monthly savings rate (%) across the year',
            leading: Icon(
              Icons.show_chart_rounded,
              color: context.appColors.income,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          if (!hasData)
            const _ChartEmptyState(
              icon: Icons.show_chart_rounded,
              message:
                  'Add income and expenses to plot your monthly savings rate.',
            )
          else
            Semantics(
              label: 'Line chart showing savings rate percentage by month.',
              child: RepaintBoundary(
                child: SizedBox(
                  height: 190,
                  child: LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: 100,
                      gridData: const FlGridData(
                        show: true,
                        horizontalInterval: 25,
                        drawVerticalLine: false,
                      ),
                      borderData: FlBorderData(show: false),
                      lineTouchData: LineTouchData(
                        enabled: true,
                        touchTooltipData: LineTouchTooltipData(
                          getTooltipColor: (_) =>
                              Theme.of(context).brightness == Brightness.dark
                              ? context.appColors.mutedSurface
                              : context.appColors.textPrimary,
                          getTooltipItems: (List<LineBarSpot> spots) {
                            return spots
                                .map((LineBarSpot spot) {
                                  final int idx = spot.x.toInt().clamp(0, 11);
                                  final MonthlySpendPoint pt = points[idx];
                                  final String label =
                                      FinanceCalculator.monthAxisLabel(
                                        pt.month,
                                      );
                                  return LineTooltipItem(
                                    '$label: ${pt.savingsRatePercent}% saved\n${formatMoney(pt.savingsMinor, currency: currency)}',
                                    const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  );
                                })
                                .toList(growable: false);
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 34,
                            interval: 25,
                            getTitlesWidget: (double value, TitleMeta meta) =>
                                Text(
                                  '${value.toInt()}%',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: context.appColors.labels,
                                      ),
                                ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            interval: 1,
                            getTitlesWidget: (double value, TitleMeta meta) {
                              final int idx = value.toInt();
                              if (idx < 0 || idx >= points.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                child: Text(
                                  FinanceCalculator.monthAxisLabel(
                                    points[idx].month,
                                    shortLetters: shortMonthLabels,
                                  ),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      lineBarsData: <LineChartBarData>[
                        LineChartBarData(
                          spots: <FlSpot>[
                            for (int i = 0; i < points.length; i++)
                              FlSpot(
                                i.toDouble(),
                                points[i].savingsRatePercent.toDouble(),
                              ),
                          ],
                          isCurved: true,
                          preventCurveOverShooting: true,
                          color: context.appColors.income,
                          barWidth: 3,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter:
                                (
                                  FlSpot spot,
                                  double percent,
                                  LineChartBarData bar,
                                  int index,
                                ) => FlDotCirclePainter(
                                  radius: 3.5,
                                  color: context.appColors.card,
                                  strokeWidth: 2,
                                  strokeColor: context.appColors.income,
                                ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              colors: <Color>[
                                context.appColors.income.withValues(
                                  alpha: 0.28,
                                ),
                                context.appColors.income.withValues(
                                  alpha: 0.02,
                                ),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ],
                    ),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : kChartAnimDuration,
                    curve: Curves.easeOutCubic,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Category-wise donut chart + ranked list.
class CategorySpendingCard extends StatefulWidget {
  const CategorySpendingCard({
    required this.breakdown,
    required this.totalExpensesMinor,
    required this.periodLabel,
    required this.currency,
    required this.categoryBudgets,
    required this.onManageCategories,
    super.key,
  });

  final List<CategorySpendSummary> breakdown;
  final int totalExpensesMinor;
  final String periodLabel;
  final String currency;
  final Map<String, int> categoryBudgets;
  final VoidCallback onManageCategories;

  @override
  State<CategorySpendingCard> createState() => _CategorySpendingCardState();
}

class _CategorySpendingCardState extends State<CategorySpendingCard> {
  int _touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Category-wise spending',
            subtitle:
                '${widget.breakdown.length} categories · ${widget.periodLabel}',
            leading: Icon(
              Icons.donut_large_rounded,
              color: context.appColors.accentOrange,
            ),
            actionLabel: 'Manage',
            onAction: widget.onManageCategories,
          ),
          const SizedBox(height: AppSpacing.x3),
          if (widget.breakdown.isEmpty || widget.totalExpensesMinor <= 0)
            const _ChartEmptyState(
              icon: Icons.donut_large_rounded,
              message: 'No expense categories have activity in this period.',
            )
          else ...<Widget>[
            Semantics(
              label:
                  'Donut chart of category-wise spending for ${widget.periodLabel}.',
              child: RepaintBoundary(
                child: SizedBox(
                  height: 195,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      PieChart(
                        PieChartData(
                          centerSpaceRadius: 46,
                          sectionsSpace: 3,
                          pieTouchData: PieTouchData(
                            enabled: true,
                            touchCallback:
                                (
                                  FlTouchEvent event,
                                  PieTouchResponse? response,
                                ) {
                                  if (!event.isInterestedForInteractions ||
                                      response?.touchedSection == null) {
                                    if (_touchedIndex != -1) {
                                      setState(() => _touchedIndex = -1);
                                    }
                                    return;
                                  }
                                  final int next = response!
                                      .touchedSection!
                                      .touchedSectionIndex;
                                  if (next != _touchedIndex) {
                                    setState(() => _touchedIndex = next);
                                  }
                                },
                          ),
                          sections: <PieChartSectionData>[
                            for (int i = 0; i < widget.breakdown.length; i++)
                              PieChartSectionData(
                                value: widget.breakdown[i].amountMinor
                                    .toDouble(),
                                color:
                                    context.appColors.chartPalette[i %
                                        context.appColors.chartPalette.length],
                                radius: i == _touchedIndex ? 52 : 44,
                                title: '',
                              ),
                          ],
                        ),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : kChartAnimDuration,
                        curve: Curves.easeOutCubic,
                      ),
                      Builder(
                        builder: (BuildContext context) {
                          final bool hasTouched =
                              _touchedIndex >= 0 &&
                              _touchedIndex < widget.breakdown.length;
                          final CategorySpendSummary? active = hasTouched
                              ? widget.breakdown[_touchedIndex]
                              : null;
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                active != null
                                    ? TextCapitalizer.label(active.categoryName)
                                    : 'Total spent',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: context.appColors.textSecondary,
                                    ),
                              ),
                              Text(
                                formatMoney(
                                  active != null
                                      ? active.amountMinor
                                      : widget.totalExpensesMinor,
                                  currency: widget.currency,
                                  compact: true,
                                ),
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.x2),
            for (int i = 0; i < widget.breakdown.length; i++)
              _RankedCategoryRow(
                item: widget.breakdown[i],
                color: context
                    .appColors
                    .chartPalette[i % context.appColors.chartPalette.length],
                currency: widget.currency,
                budgetMinor:
                    widget.categoryBudgets[widget.breakdown[i].categoryId] ?? 0,
              ),
          ],
        ],
      ),
    );
  }
}

class _RankedCategoryRow extends StatelessWidget {
  const _RankedCategoryRow({
    required this.item,
    required this.color,
    required this.currency,
    required this.budgetMinor,
  });

  final CategorySpendSummary item;
  final Color color;
  final String currency;
  final int budgetMinor;

  @override
  Widget build(BuildContext context) {
    final int percent = item.sharePercent.round();
    final double barRatio = (item.sharePercent / 100.0).clamp(0.0, 1.0);
    final bool overBudget = budgetMinor > 0 && item.amountMinor > budgetMinor;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Row(
        children: <Widget>[
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  TextCapitalizer.label(item.categoryName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: barRatio,
                    minHeight: 5,
                    color: color,
                    backgroundColor: context.appColors.border,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.x3),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                formatMoney(item.amountMinor, currency: currency),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Text(
                budgetMinor > 0
                    ? '$percent% · ${formatMoney(budgetMinor, currency: currency)} limit'
                    : '$percent% · ${item.transactionCount}x',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: overBudget
                      ? context.appColors.brandStart
                      : context.appColors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Daily average card: current period vs previous period daily spend.
class DailyAverageCard extends StatelessWidget {
  const DailyAverageCard({
    required this.stats,
    required this.currentLabel,
    required this.previousLabel,
    required this.currency,
    super.key,
  });

  final DailyAverageStats stats;
  final String currentLabel;
  final String previousLabel;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final bool hasData =
        stats.currentTotalMinor > 0 || stats.previousTotalMinor > 0;
    final double maxY = FinanceCalculator.safeChartMaxY(<double>[
      stats.currentDailyMinor / 100.0,
      stats.previousDailyMinor / 100.0,
    ], fallback: 100);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Daily average',
            subtitle: 'Average spend per day vs previous period',
            leading: Icon(Icons.today_rounded, color: context.appColors.amber),
          ),
          const SizedBox(height: AppSpacing.x3),
          if (!hasData)
            const _ChartEmptyState(
              icon: Icons.today_rounded,
              message: 'No expenses recorded yet to compare daily averages.',
            )
          else ...<Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        currentLabel,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: context.appColors.textSecondary),
                      ),
                      Text(
                        '${formatMoney(stats.currentDailyMinor, currency: currency)} / day',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: context.appColors.brandStart,
                            ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        previousLabel,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: context.appColors.textSecondary),
                      ),
                      Text(
                        '${formatMoney(stats.previousDailyMinor, currency: currency)} / day',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: context.appColors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.x3),
            Semantics(
              label:
                  'Bar comparison of daily average spend between $previousLabel and $currentLabel.',
              child: RepaintBoundary(
                child: SizedBox(
                  height: 110,
                  child: BarChart(
                    BarChartData(
                      minY: 0,
                      maxY: maxY,
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      alignment: BarChartAlignment.spaceEvenly,
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) =>
                              Theme.of(context).brightness == Brightness.dark
                              ? context.appColors.mutedSurface
                              : context.appColors.textPrimary,
                          getTooltipItem:
                              (
                                BarChartGroupData group,
                                int groupIndex,
                                BarChartRodData rod,
                                int rodIndex,
                              ) {
                                final bool isCurrent = group.x == 1;
                                return BarTooltipItem(
                                  '${isCurrent ? currentLabel : previousLabel}\n${formatMoney(isCurrent ? stats.currentDailyMinor : stats.previousDailyMinor, currency: currency)} / day',
                                  const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                );
                              },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            getTitlesWidget: (double value, TitleMeta meta) =>
                                SideTitleWidget(
                                  meta: meta,
                                  child: Text(
                                    value.toInt() == 0
                                        ? previousLabel
                                        : currentLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                                ),
                          ),
                        ),
                      ),
                      barGroups: <BarChartGroupData>[
                        BarChartGroupData(
                          x: 0,
                          barRods: <BarChartRodData>[
                            BarChartRodData(
                              toY: stats.previousDailyMinor / 100.0,
                              color: context.appColors.labels.withValues(
                                alpha: 0.45,
                              ),
                              width: 34,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(8),
                              ),
                            ),
                          ],
                        ),
                        BarChartGroupData(
                          x: 1,
                          barRods: <BarChartRodData>[
                            BarChartRodData(
                              toY: stats.currentDailyMinor / 100.0,
                              color: context.appColors.brandStart,
                              width: 34,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : kChartAnimDuration,
                    curve: Curves.easeOutCubic,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Monthly comparison card: current period vs previous period broken down by category.
class MonthlyComparisonCard extends StatelessWidget {
  const MonthlyComparisonCard({
    required this.items,
    required this.currentLabel,
    required this.previousLabel,
    required this.currency,
    super.key,
  });

  final List<CategoryMonthlyComparisonItem> items;
  final String currentLabel;
  final String previousLabel;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final List<CategoryMonthlyComparisonItem> topItems = items
        .take(5)
        .toList(growable: false);
    final int maxPeak = topItems.fold<int>(0, (
      int peak,
      CategoryMonthlyComparisonItem e,
    ) {
      final int localMax = e.currentMinor > e.previousMinor
          ? e.currentMinor
          : e.previousMinor;
      return localMax > peak ? localMax : peak;
    });

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Monthly comparison',
            subtitle: '$currentLabel vs $previousLabel by category',
            leading: Icon(
              Icons.compare_arrows_rounded,
              color: context.appColors.gradientMiddle,
            ),
          ),
          const SizedBox(height: AppSpacing.x3),
          if (topItems.isEmpty || maxPeak <= 0)
            const _ChartEmptyState(
              icon: Icons.compare_arrows_rounded,
              message: 'No category data available to compare across periods.',
            )
          else ...<Widget>[
            Semantics(
              label:
                  'Category comparison between $currentLabel and $previousLabel.',
              child: RepaintBoundary(
                child: Column(
                  children: <Widget>[
                    for (final CategoryMonthlyComparisonItem item in topItems)
                      _CategoryComparisonRow(
                        item: item,
                        maxPeak: maxPeak,
                        currency: currency,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.x1),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _ChartLegendDot(
                  color: context.appColors.brandStart,
                  label: currentLabel,
                ),
                const SizedBox(width: AppSpacing.x4),
                _ChartLegendDot(
                  color: context.appColors.labels.withValues(alpha: 0.45),
                  label: previousLabel,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryComparisonRow extends StatelessWidget {
  const _CategoryComparisonRow({
    required this.item,
    required this.maxPeak,
    required this.currency,
  });

  final CategoryMonthlyComparisonItem item;
  final int maxPeak;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final double currentRatio = maxPeak <= 0
        ? 0.0
        : (item.currentMinor / maxPeak).clamp(0.0, 1.0);
    final double prevRatio = maxPeak <= 0
        ? 0.0
        : (item.previousMinor / maxPeak).clamp(0.0, 1.0);
    final double? pct = item.percentChange;
    final String deltaText = pct == null
        ? (item.currentMinor > 0 ? 'New' : '—')
        : '${pct >= 0 ? '+' : ''}${pct.round()}%';
    final Color deltaColor = pct == null
        ? context.appColors.accentOrange
        : pct <= 0
        ? context.appColors.income
        : context.appColors.error;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  TextCapitalizer.label(item.categoryName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                formatMoney(item.currentMinor, currency: currency),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: deltaColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  deltaText,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: deltaColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: currentRatio,
              minHeight: 6,
              color: context.appColors.brandStart,
              backgroundColor: context.appColors.border,
            ),
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: prevRatio,
              minHeight: 5,
              color: context.appColors.labels.withValues(alpha: 0.55),
              backgroundColor: context.appColors.mutedSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChartEmptyState extends StatelessWidget {
  const _ChartEmptyState({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.x4,
        vertical: AppSpacing.x5,
      ),
      decoration: BoxDecoration(
        color: context.appColors.mutedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 28, color: context.appColors.labels),
          const SizedBox(height: AppSpacing.x2),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.appColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  const _ChartLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: AppSpacing.x1),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}
