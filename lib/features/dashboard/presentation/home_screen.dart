import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/date_formatters.dart';
import '../../../core/utils/financial_summary.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/sharing_calculator.dart';
import '../../../core/utils/text_capitalizer.dart';
import '../../../core/utils/transaction_deduplicator.dart';
import '../../../core/utils/window_size_class.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/budget_goal_card.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/offline_banner.dart';
import '../../../core/widgets/responsive_builder.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../features/data/expense_data_provider.dart';
import '../../../features/notifications/notification_center_controller.dart';
import '../../../models/expense_category.dart';
import '../../../models/expense_transaction.dart';

class _HomeViewData {
  const _HomeViewData({
    required this.summary,
    required this.recent,
    required this.categoryTotals,
    required this.trajectoryValues,
  });

  final MonthlyFinancialSummary summary;
  final List<ExpenseTransaction> recent;
  final Map<String, int> categoryTotals;
  final List<int> trajectoryValues;
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  List<ExpenseTransaction>? _cachedTx;
  int? _cachedSalaryMinor;
  String? _cachedSetupMonth;
  int? _cachedYear;
  int? _cachedMonth;
  _HomeViewData? _cachedView;

  _HomeViewData _getViewData(ExpenseDataState data, DateTime now) {
    final bool cacheHit =
        _cachedView != null &&
        identical(_cachedTx, data.transactions) &&
        _cachedSalaryMinor == data.salaryMinor &&
        _cachedSetupMonth == data.setupMonth &&
        _cachedYear == now.year &&
        _cachedMonth == now.month;
    if (cacheHit) return _cachedView!;

    final List<ExpenseTransaction> uniqueTransactions =
        deduplicateExpenseTransactions(data.transactions);
    final MonthlyFinancialSummary summary = computeMonthlySummary(
      transactions: uniqueTransactions,
      targetMonth: now,
      salarySettingMinor: data.salaryMinor,
      setupMonth: data.setupMonth,
    );
    final List<ExpenseTransaction> recent = _topRecentTransactions(
      uniqueTransactions,
      limit: 5,
    );
    final Map<String, int> categoryTotals = _categoryTotalsForMonth(
      uniqueTransactions,
      now,
    );
    final List<int> trajectoryValues = _computeMonthlyTrajectory(
      uniqueTransactions,
      now,
    );

    final _HomeViewData computed = _HomeViewData(
      summary: summary,
      recent: recent,
      categoryTotals: categoryTotals,
      trajectoryValues: trajectoryValues,
    );
    _cachedTx = data.transactions;
    _cachedSalaryMinor = data.salaryMinor;
    _cachedSetupMonth = data.setupMonth;
    _cachedYear = now.year;
    _cachedMonth = now.month;
    _cachedView = computed;
    return computed;
  }

  @override
  Widget build(BuildContext context) {
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final DateTime now = DateTime.now();
    final _HomeViewData view = _getViewData(data, now);
    final MonthlyFinancialSummary summary = view.summary;
    final int expenses = summary.expensesMinor;
    final int salary = summary.effectiveSalaryMinor;
    final int remaining = summary.remainingBalanceMinor;
    final List<ExpenseTransaction> recent = view.recent;
    final Map<String, int> categoryTotals = view.categoryTotals;
    final int expenseCount = summary.expenseCount;

    return ResponsiveBuilder(
      builder: (BuildContext context, BoxConstraints constraints, WindowSizeClass sizeClass) {
        final double padding = sizeClass.pagePadding;

        final bool isInitialLoading = data.isInitialLoading;
        final double safeTop = MediaQuery.paddingOf(context).top;
        final double textScale = MediaQuery.textScalerOf(context)
            .scale(1.0)
            .clamp(1.0, 2.0);
        final double headerOverlapBottom = 66 + (textScale - 1.0) * 16;
        final double headerInnerBottom = 70 + (textScale - 1.0) * 16;

        return RefreshIndicator(
          color: context.appColors.brandStart,
          backgroundColor: context.appColors.card,
          onRefresh: () async {
            if (data.isConnected) {
              await ref.read(expenseDataProvider.notifier).refresh();
            }
          },
          child: SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSpacing.contentMaxWidth,
                ),
                child: CustomScrollView(
                  key: const PageStorageKey<String>('home-scroll'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: <Widget>[
                    SliverToBoxAdapter(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: headerOverlapBottom,
                            ),
                            child: RepaintBoundary(
                              child: GradientHeader(
                                padding: EdgeInsets.fromLTRB(
                                  padding,
                                  safeTop + AppSpacing.x4,
                                  padding,
                                  headerInnerBottom,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: <Widget>[
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: const Color(0x28FFFFFF),
                                            borderRadius: BorderRadius.circular(
                                              AppRadius.tile,
                                            ),
                                            border: Border.all(
                                              color: const Color(0x38FFFFFF),
                                              width: 1.5,
                                            ),
                                          ),
                                          alignment: Alignment.center,
                                          child:
                                              data.displayName.trim().isNotEmpty
                                              ? Text(
                                                  data.displayName
                                                      .trim()
                                                      .substring(0, 1)
                                                      .toUpperCase(),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 18,
                                                  ),
                                                )
                                              : const Icon(
                                                  Icons
                                                      .account_balance_wallet_rounded,
                                                  color: Colors.white,
                                                  size: 22,
                                                ),
                                        ),
                                        const SizedBox(width: AppSpacing.x3),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              if (isInitialLoading &&
                                                  data.displayName
                                                      .trim()
                                                      .isEmpty)
                                                const SkeletonBox(
                                                  width: 160,
                                                  height: 18,
                                                  borderRadius: 6,
                                                  baseColor: Colors.white,
                                                )
                                              else
                                                Text(
                                                  data.displayName
                                                          .trim()
                                                          .isNotEmpty
                                                      ? data.displayName.trim()
                                                      : 'Kanakupillai',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                              const SizedBox(height: 4),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: <Widget>[
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal:
                                                              AppSpacing.x2,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                        0x24FFFFFF,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            AppRadius.pill,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      formatMonthLabel(now),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: Colors.white,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            letterSpacing: 0,
                                                          ),
                                                    ),
                                                  ),
                                                  if (data.isConnected &&
                                                      (data.syncStatus ==
                                                              SyncStatus
                                                                  .syncing ||
                                                          data.syncStatus ==
                                                              SyncStatus
                                                                  .offline))
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal:
                                                                AppSpacing.x2,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0x2EFFFFFF,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              AppRadius.pill,
                                                            ),
                                                      ),
                                                      child: Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: <Widget>[
                                                          if (data.syncStatus ==
                                                              SyncStatus
                                                                  .syncing)
                                                            const SizedBox(
                                                              width: 10,
                                                              height: 10,
                                                              child: CircularProgressIndicator(
                                                                strokeWidth:
                                                                    1.6,
                                                                valueColor:
                                                                    AlwaysStoppedAnimation<
                                                                      Color
                                                                    >(
                                                                      Colors
                                                                          .white,
                                                                    ),
                                                              ),
                                                            )
                                                          else
                                                            const Icon(
                                                              Icons
                                                                  .cloud_off_rounded,
                                                              size: 11,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            data.syncStatus ==
                                                                    SyncStatus
                                                                        .syncing
                                                                ? 'Syncing…'
                                                                : 'Offline · Cached',
                                                            style:
                                                                Theme.of(
                                                                  context,
                                                                ).textTheme.labelSmall?.copyWith(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize:
                                                                      10.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  letterSpacing:
                                                                      0,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.x2),
                                        Consumer(
                                          builder:
                                              (
                                                BuildContext context,
                                                WidgetRef ref,
                                                Widget? _,
                                              ) {
                                                final int unread = ref
                                                    .watch(
                                                      notificationCenterProvider,
                                                    )
                                                    .unreadCount;
                                                return Container(
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                      0x1FFFFFFF,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadius.tile,
                                                        ),
                                                  ),
                                                  child: IconButton(
                                                    tooltip: 'Notifications',
                                                    onPressed: () => context
                                                        .push('/notifications'),
                                                    icon: Badge(
                                                      isLabelVisible:
                                                          unread > 0,
                                                      label: Text(
                                                        unread > 99
                                                            ? '99+'
                                                            : '$unread',
                                                      ),
                                                      child: const Icon(
                                                        Icons
                                                            .notifications_none_rounded,
                                                        color: Colors.white,
                                                        size: 22,
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.x5),
                                    Text(
                                      'MONTHLY BALANCE',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color:
                                                AppColors.onGradientSecondary,
                                            letterSpacing: 1.2,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    const SizedBox(height: AppSpacing.x1),
                                    if (isInitialLoading) ...<Widget>[
                                      const SizedBox(height: 4),
                                      const SkeletonBox(
                                        width: 190,
                                        height: 36,
                                        borderRadius: 10,
                                        baseColor: Colors.white,
                                      ),
                                      const SizedBox(height: 8),
                                      const SkeletonBox(
                                        width: 150,
                                        height: 14,
                                        borderRadius: 6,
                                        baseColor: Colors.white,
                                      ),
                                    ] else ...<Widget>[
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: AmountText(
                                          minorUnits: remaining,
                                          currency: data.currency,
                                          semanticsPrefix: 'Monthly balance',
                                          style: Theme.of(context)
                                              .textTheme
                                              .displaySmall
                                              ?.copyWith(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                              ),
                                          animate: data.isConnected,
                                        ),
                                      ),
                                      const SizedBox(height: AppSpacing.x1),
                                      Text(
                                        data.isConnected
                                            ? 'After this month’s expenses'
                                            : 'Connect your sheet to load your balance',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color:
                                                  AppColors.onGradientSecondary,
                                            ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: padding,
                            right: padding,
                            bottom: 14,
                            child: FloatingActionCard(
                              actions: <QuickAction>[
                                QuickAction(
                                  label: 'Expense',
                                  icon: Icons.add_rounded,
                                  onPressed: () =>
                                      context.go('/add?type=expense'),
                                ),
                                QuickAction(
                                  label: 'Income',
                                  icon: Icons.south_west_rounded,
                                  color: context.appColors.income,
                                  onPressed: () =>
                                      context.go('/add?type=income'),
                                ),
                                QuickAction(
                                  label: 'Journal',
                                  icon: Icons.receipt_long_outlined,
                                  color: context.appColors.amber,
                                  onPressed: () => context.go('/journal'),
                                ),
                                QuickAction(
                                  label: 'More',
                                  icon: Icons.more_horiz_rounded,
                                  color: context.appColors.labels,
                                  onPressed: () => _showMore(context),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: SizedBox(height: AppSpacing.x2),
                    ),
                    if (data.isConnected &&
                        !data.hasLoadedOnce &&
                        !data.loading &&
                        data.transactions.isEmpty &&
                        data.error != null)
                      SliverToBoxAdapter(
                        child: AppErrorScreen(
                          key: const Key('home-error-screen'),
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
                        ),
                      )
                    else ...<Widget>[
                      if (data.error != null)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              padding,
                              0,
                              padding,
                              AppSpacing.x3,
                            ),
                            child: OfflineBanner(
                              message: data.error!,
                              failure: data.failure,
                              onRetry: () => ref
                                  .read(expenseDataProvider.notifier)
                                  .refresh(),
                            ),
                          ),
                        ),
                      if (isInitialLoading ||
                          (data.loading &&
                              data.transactions.isEmpty &&
                              data.isConnected))
                        const SliverToBoxAdapter(child: DashboardSkeleton())
                      else ...<Widget>[
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          padding,
                          0,
                          padding,
                          AppSpacing.x4,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: ResponsiveGrid(
                            compactColumns: 2,
                            mediumColumns: 2,
                            expandedColumns: 4,
                            spacing: AppSpacing.x2,
                            children: <Widget>[
                              KpiCard(
                                label: 'Monthly salary',
                                value: formatMoney(
                                  salary,
                                  currency: data.currency,
                                ),
                                detail: summary.salaryOverriddenByTransaction
                                    ? 'Overridden by Salary entry'
                                    : (data.isConnected
                                          ? 'Configured in Settings'
                                          : 'Connect sheet to configure'),
                                icon: Icons.account_balance_outlined,
                              ),
                              KpiCard(
                                label: 'Expenses',
                                value: formatMoney(
                                  expenses,
                                  currency: data.currency,
                                ),
                                detail: '$expenseCount transactions',
                                icon: Icons.trending_down_rounded,
                                valueColor: context.appColors.brandStart,
                              ),
                              KpiCard(
                                label: 'Extra income',
                                value:
                                    '+${formatMoney(summary.extraIncomeMinor, currency: data.currency)}',
                                detail: 'Freelancing, business & other',
                                icon: Icons.trending_up_rounded,
                                valueColor: context.appColors.income,
                              ),
                              KpiCard(
                                label: 'Savings rate',
                                value: '${summary.savingsRatePercent}%',
                                detail: 'Based on monthly balance',
                                icon: Icons.savings_outlined,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Dashboard banner slot: Budget goal card
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          padding,
                          0,
                          padding,
                          AppSpacing.x4,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: BudgetGoalCard(
                            spentMinor: expenses,
                            monthlyBudgetMinor: data.monthlyBudgetMinor,
                            currency: data.currency,
                            isConnected: data.isConnected,
                          ),
                        ),
                      ),
                      Builder(
                        builder: (BuildContext context) {
                          final SharingDashboardSummary sharing = ref.watch(
                            sharingSummaryProvider,
                          );
                          if (sharing.totalOthersOweYouMinor == 0 &&
                              sharing.totalYouOweMinor == 0 &&
                              sharing.totalSettledMinor == 0) {
                            return const SliverToBoxAdapter(
                              child: SizedBox.shrink(),
                            );
                          }
                          return SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              padding,
                              0,
                              padding,
                              AppSpacing.x4,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: SurfaceCard(
                                onTap: () => context.push('/splits'),
                                padding: const EdgeInsets.all(AppSpacing.x3),
                                child: Row(
                                  children: <Widget>[
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color:
                                            context.appColors.orangePillSurface,
                                        borderRadius: BorderRadius.circular(
                                          AppRadius.tile - 4,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(
                                        AppIcons.split,
                                        color: context.appColors.brandStart,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.x3),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            'Splits & Settlements',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          Text(
                                            'You owe ${formatMoney(sharing.totalYouOweMinor, currency: data.currency)} · Others owe ${formatMoney(sharing.totalOthersOweYouMinor, currency: data.currency)}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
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
                                      AppIcons.chevronRight,
                                      color: context.appColors.labels,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      if (!data.isConnected)
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            padding,
                            0,
                            padding,
                            AppSpacing.x4,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: SurfaceCard(
                              child: Column(
                                children: <Widget>[
                                  const EmptyState(
                                    icon: Icons.cloud_off_outlined,
                                    title: 'Connect your Google Sheet',
                                    message: 'Your balance, summaries, charts and recent transactions will appear here after your spreadsheet is connected.',
                                  ),
                                  const SizedBox(height: AppSpacing.x3),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        context.push('/connect-spreadsheet'),
                                    icon: const Icon(Icons.link_rounded),
                                    label: const Text('Connect spreadsheet'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (data.isConnected) ...<Widget>[
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            padding,
                            0,
                            padding,
                            AppSpacing.x4,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: _MonthlyTrajectory(
                              values: view.trajectoryValues,
                              now: now,
                              currency: data.currency,
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            padding,
                            0,
                            padding,
                            AppSpacing.x4,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: RepaintBoundary(
                              child: _CategorySummary(
                                categories: data.categories,
                                totals: categoryTotals,
                                total: expenses,
                                currency: data.currency,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            padding,
                            0,
                            padding,
                            AppSpacing.x4,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: RepaintBoundary(
                              child: SurfaceCard(
                                child: Column(
                                  children: <Widget>[
                                    SectionHeader(
                                      title: 'Recent transactions',
                                      subtitle: 'Latest entries in your sheet',
                                      actionLabel: 'View all',
                                      onAction: () => context.go('/journal'),
                                    ),
                                    const SizedBox(height: AppSpacing.x2),
                                    if (recent.isEmpty)
                                      const EmptyState(
                                        icon: Icons.receipt_long_outlined,
                                        title: 'No transactions yet',
                                        message: 'Add your first expense or income to get started.',
                                      )
                                    else
                                      for (
                                        int i = 0;
                                        i < recent.length && i < 5;
                                        i++
                                      )
                                        _TransactionTile(
                                          key: ValueKey<String>(
                                            recent[i].id.isNotEmpty
                                                ? 'recent-tx-${recent[i].id}'
                                                : 'recent-tx-idx-$i',
                                          ),
                                          item: recent[i],
                                          currency: data.currency,
                                          onTap: () => context.push(
                                            '/transaction/${recent[i].id}',
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Returns up to [limit] unique most recent transactions in O(n) without
  /// sorting the entire transaction history on every dashboard rebuild.
  static List<ExpenseTransaction> _topRecentTransactions(
    List<ExpenseTransaction> items, {
    required int limit,
  }) {
    if (items.isEmpty || limit <= 0) return const <ExpenseTransaction>[];
    final List<ExpenseTransaction> deduped = deduplicateExpenseTransactions(
      items,
    );
    final List<ExpenseTransaction> top = <ExpenseTransaction>[];
    for (final ExpenseTransaction item in deduped) {
      if (top.length < limit) {
        top.add(item);
        int i = top.length - 1;
        while (i > 0 &&
            compareTransactionsChronological(top[i], top[i - 1]) < 0) {
          final ExpenseTransaction swap = top[i - 1];
          top[i - 1] = top[i];
          top[i] = swap;
          i--;
        }
      } else if (compareTransactionsChronological(item, top.last) < 0) {
        top[top.length - 1] = item;
        int i = top.length - 1;
        while (i > 0 &&
            compareTransactionsChronological(top[i], top[i - 1]) < 0) {
          final ExpenseTransaction swap = top[i - 1];
          top[i - 1] = top[i];
          top[i] = swap;
          i--;
        }
      }
    }
    return List<ExpenseTransaction>.unmodifiable(top);
  }

  static List<int> _computeMonthlyTrajectory(
    List<ExpenseTransaction> items,
    DateTime now,
  ) {
    final DateTime firstMonth = DateTime(now.year, now.month - 5);
    final int baseMonthIndex = firstMonth.year * 12 + firstMonth.month - 1;
    final List<int> values = List<int>.filled(6, 0);
    for (final ExpenseTransaction item in items) {
      if (item.type != TransactionType.expense) continue;
      final int offset =
          (item.occurredAt.year * 12 + item.occurredAt.month - 1) -
          baseMonthIndex;
      if (offset >= 0 && offset < 6) {
        values[offset] += item.amountMinor;
      }
    }
    return List<int>.unmodifiable(values);
  }

  static Map<String, int> _categoryTotalsForMonth(
    List<ExpenseTransaction> items,
    DateTime month,
  ) {
    final Map<String, int> totals = <String, int>{};
    for (final ExpenseTransaction item in items) {
      if (item.type != TransactionType.expense ||
          item.occurredAt.year != month.year ||
          item.occurredAt.month != month.month) {
        continue;
      }
      totals.update(
        item.categoryId,
        (int old) => old + item.amountMinor,
        ifAbsent: () => item.amountMinor,
      );
    }
    return totals;
  }

  void _showMore(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Wrap(
          children: <Widget>[
            ListTile(
              leading: const Icon(AppIcons.split),
              title: const Text('Splits & Settlements'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/splits');
              },
            ),
            ListTile(
              leading: const Icon(AppIcons.people),
              title: const Text('People'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/people');
              },
            ),
            ListTile(
              leading: const Icon(AppIcons.category),
              title: const Text('Categories'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/categories');
              },
            ),
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: const Text('Budgets'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/budgets');
              },
            ),
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: const Text('Spreadsheet connection'),
              onTap: () {
                Navigator.pop(sheetContext);
                context.push('/connect-spreadsheet');
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyTrajectory extends StatelessWidget {
  const _MonthlyTrajectory({
    required this.values,
    required this.now,
    required this.currency,
  });

  final List<int> values;
  final DateTime now;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final List<DateTime> months = List<DateTime>.generate(
      6,
      (int index) => DateTime(now.year, now.month - 5 + index),
    );
    final int maxValue = values.fold<int>(
      0,
      (int max, int value) => value > max ? value : max,
    );
    final compact = context.windowSizeClass.isCompact;
    return RepaintBoundary(
      child: SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SectionHeader(
              title: 'Monthly expense trajectory',
              subtitle: 'Compare your spending over the last six months',
              leading: Icon(
                Icons.bar_chart_rounded,
                color: context.appColors.brandStart,
              ),
            ),
            const SizedBox(height: AppSpacing.x4),
            SizedBox(
              height: context.responsiveValue(
                compact: 190,
                medium: 218,
                expanded: 238,
              ),
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxValue == 0 ? 100 : (maxValue / 100) * 1.25,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      fitInsideHorizontally: true,
                      fitInsideVertically: true,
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
                        reservedSize: 32,
                        getTitlesWidget: (double value, TitleMeta meta) {
                          final int index = value.toInt();
                          if (index < 0 || index >= months.length) {
                            return const SizedBox.shrink();
                          }
                          final bool isCurrent = index == months.length - 1;
                          return SideTitleWidget(
                            meta: meta,
                            space: 6,
                            child: Text(
                              DateFormat('MMM').format(months[index]),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: isCurrent
                                        ? context.appColors.brandStart
                                        : context.appColors.textSecondary,
                                    fontWeight: isCurrent
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: <BarChartGroupData>[
                    for (int i = 0; i < values.length; i++)
                      BarChartGroupData(
                        x: i,
                        barRods: <BarChartRodData>[
                          BarChartRodData(
                            toY: values[i] <= 0 ? 1.0 : values[i] / 100,
                            width: compact ? 22 : 26,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: i == values.length - 1
                                  ? <Color>[
                                      context.appColors.brandStart,
                                      context.appColors.accentOrange,
                                    ]
                                  : <Color>[
                                      context.appColors.border,
                                      context.appColors.border,
                                    ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.x3),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.x3,
                vertical: AppSpacing.x2,
              ),
              decoration: BoxDecoration(
                color: context.appColors.pageBackground,
                borderRadius: BorderRadius.circular(AppRadius.tile),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: context.appColors.brandStart,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.x2),
                  Text(
                    'This month',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: context.appColors.textSecondary),
                  ),
                  const Spacer(),
                  Text(
                    formatMoney(
                      values.isEmpty ? 0 : values.last,
                      currency: currency,
                    ),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: context.appColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategorySummary extends StatelessWidget {
  const _CategorySummary({
    required this.categories,
    required this.totals,
    required this.total,
    required this.currency,
  });

  final List<ExpenseCategory> categories;
  final Map<String, int> totals;
  final int total;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final List<ExpenseCategory> used =
        categories
            .where(
              (ExpenseCategory category) =>
                  category.type == 'expense' && (totals[category.id] ?? 0) > 0,
            )
            .toList()
          ..sort(
            (ExpenseCategory a, ExpenseCategory b) =>
                (totals[b.id] ?? 0).compareTo(totals[a.id] ?? 0),
          );
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SectionHeader(
            title: 'Category spend',
            subtitle:
                'Total ${formatMoney(total, currency: currency)} this month',
            leading: Icon(
              Icons.donut_large_rounded,
              color: context.appColors.accentOrange,
            ),
            actionLabel: 'View',
            onAction: () => context.push('/categories'),
          ),
          const SizedBox(height: AppSpacing.x3),
          if (used.isEmpty)
            Text(
              'No expense categories have spending this month.',
              style: TextStyle(color: context.appColors.textSecondary),
            )
          else
            for (final ExpenseCategory category in used.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.x3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: context.appColors.accentOrange,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        Expanded(
                          child: Text(
                            TextCapitalizer.label(category.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w500),
                          ),
                        ),
                        Text(
                          formatMoney(
                            totals[category.id] ?? 0,
                            currency: currency,
                          ),
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                        const SizedBox(width: AppSpacing.x2),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 42),
                          child: Text(
                            '${total == 0 ? 0 : ((totals[category.id] ?? 0) * 100 / total).round()}%',
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: context.appColors.textSecondary,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: total == 0
                            ? 0.0
                            : ((totals[category.id] ?? 0) / total).clamp(
                                0.0,
                                1.0,
                              ),
                        minHeight: 4,
                        backgroundColor: context.appColors.divider,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          context.appColors.accentOrange,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    super.key,
    required this.item,
    required this.currency,
    required this.onTap,
  });
  final ExpenseTransaction item;
  final String currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool isIncome = item.type == TransactionType.income;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.x2,
          horizontal: AppSpacing.x1,
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 20,
              backgroundColor: isIncome
                  ? context.appColors.incomeSurface
                  : context.appColors.orangePillSurface,
              child: Icon(
                isIncome ? Icons.south_west_rounded : Icons.north_east_rounded,
                color: isIncome
                    ? context.appColors.income
                    : context.appColors.brandStart,
                size: 18,
              ),
            ),
            const SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${TextCapitalizer.label(item.categoryName)} · ${formatDate(item.occurredAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: context.appColors.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.x2),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.responsiveValue(compact: 110, medium: 144),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  '${isIncome ? '+' : '−'}${formatMoney(item.amountMinor, currency: currency)}',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: isIncome
                        ? context.appColors.income
                        : context.appColors.brandStart,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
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
