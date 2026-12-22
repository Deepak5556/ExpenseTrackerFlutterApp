import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';
import '../utils/window_size_class.dart';
import 'responsive_layout.dart';

/// Shimmering/pulsing placeholder box for smooth skeleton loading states.
/// Automatically respects reduced-motion system preferences.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    required this.width,
    required this.height,
    this.borderRadius = AppRadius.card,
    this.baseColor,
    super.key,
  });

  final double width;
  final double height;
  final double borderRadius;
  final Color? baseColor;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _animation = Tween<double>(
      begin: 0.38,
      end: 0.78,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context)) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color fill = widget.baseColor ?? context.appColors.divider;
    return AnimatedBuilder(
      animation: _animation,
      builder: (BuildContext context, Widget? child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: fill.withValues(
              alpha: MediaQuery.disableAnimationsOf(context)
                  ? 0.55
                  : _animation.value,
            ),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

/// Skeleton layout matching the Home Dashboard KPI grid, chart card, and recent items
/// to eliminate layout shifts while initial Google Sheets data loads.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final double padding = context.windowSizeClass.pagePadding;
    final bool compact = context.windowSizeClass.isCompact;
    final double kpiHeight = compact ? 114 : 122;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: padding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ResponsiveGrid(
            compactColumns: 2,
            mediumColumns: 2,
            expandedColumns: 4,
            spacing: AppSpacing.x2,
            children: <Widget>[
              for (int i = 0; i < 4; i++)
                SkeletonBox(
                  width: double.infinity,
                  height: kpiHeight,
                  borderRadius: AppRadius.card,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.x4),
          SkeletonBox(
            width: double.infinity,
            height: compact ? 275 : 305,
            borderRadius: AppRadius.card,
          ),
          const SizedBox(height: AppSpacing.x4),
          const SkeletonBox(
            width: double.infinity,
            height: 210,
            borderRadius: AppRadius.card,
          ),
          const SizedBox(height: AppSpacing.x4),
          const SkeletonBox(
            width: double.infinity,
            height: 240,
            borderRadius: AppRadius.card,
          ),
          const SizedBox(height: AppSpacing.x4),
        ],
      ),
    );
  }
}

/// Analytics screen skeleton matching the period header, 2x2 KPIs, chart card, and breakdown.
class AnalyticsSkeleton extends StatelessWidget {
  const AnalyticsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final bool compact = context.windowSizeClass.isCompact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SkeletonBox(
          width: double.infinity,
          height: 120,
          borderRadius: AppRadius.card,
        ),
        const SizedBox(height: AppSpacing.x3),
        ResponsiveGrid(
          compactColumns: 2,
          mediumColumns: 2,
          expandedColumns: 4,
          spacing: AppSpacing.x2,
          children: <Widget>[
            for (int i = 0; i < 4; i++)
              SkeletonBox(
                width: double.infinity,
                height: compact ? 114 : 122,
                borderRadius: AppRadius.card,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.x3),
        SkeletonBox(
          width: double.infinity,
          height: compact ? 290 : 320,
          borderRadius: AppRadius.card,
        ),
        const SizedBox(height: AppSpacing.x3),
        const SkeletonBox(
          width: double.infinity,
          height: 200,
          borderRadius: AppRadius.card,
        ),
      ],
    );
  }
}

/// Transaction list skeleton displayed during loading in Journal screen.
class TransactionListSkeleton extends StatelessWidget {
  const TransactionListSkeleton({this.itemCount = 6, super.key});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.appColors.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: context.appColors.border),
      ),
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        padding: const EdgeInsets.all(AppSpacing.x3),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const Divider(height: 16),
        itemBuilder: (_, _) => const Row(
          children: <Widget>[
            SkeletonBox(width: 40, height: 40, borderRadius: 20),
            SizedBox(width: AppSpacing.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SkeletonBox(width: 140, height: 14, borderRadius: 6),
                  SizedBox(height: 6),
                  SkeletonBox(width: 96, height: 12, borderRadius: 6),
                ],
              ),
            ),
            SizedBox(width: AppSpacing.x3),
            SkeletonBox(width: 72, height: 16, borderRadius: 6),
          ],
        ),
      ),
    );
  }
}
