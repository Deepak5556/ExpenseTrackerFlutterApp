import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/cache_config.dart';
import '../core/storage/cache_manager.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/ad_slot.dart';
import '../core/widgets/design_system_widgets.dart';
import '../core/widgets/new_year_dialog.dart';
import '../core/widgets/responsive_builder.dart';
import '../core/utils/window_size_class.dart';
import '../features/authentication/auth_controller.dart'
    show authControllerProvider;
import '../features/data/expense_data_provider.dart';
import '../features/settings/notification_settings_controller.dart';
import '../features/settings/presentation/notification_settings_section.dart';
import '../services/ads_service.dart';
import '../services/year_workspace_service.dart';
import 'back_navigation_coordinator.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static AppShellState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AppShellState>();

  @override
  ConsumerState<AppShell> createState() => AppShellState();
}

class AppShellState extends ConsumerState<AppShell> {
  bool _promptShownThisLaunch = false;
  bool _yearCheckStarted = false;
  DateTime? _lastHomeBackPressAt;
  bool _handlingBack = false;
  final Map<int, BuildContext> _branchContexts = <int, BuildContext>{};

  void _registerBranchContext(int branchIndex, BuildContext branchContext) {
    _branchContexts[branchIndex] = branchContext;
  }

  void _unregisterBranchContext(int branchIndex, BuildContext branchContext) {
    if (identical(_branchContexts[branchIndex], branchContext)) {
      _branchContexts.remove(branchIndex);
    }
  }

  void _resetBranchScrollPositions(int branchIndex) {
    final BuildContext? branchContext = _branchContexts[branchIndex];
    if (branchContext is! Element || !branchContext.mounted) return;

    void resetElementTree(Element element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final ScrollableState scrollable = element.state as ScrollableState;
        final AxisDirection dir = scrollable.axisDirection;
        if ((dir == AxisDirection.down || dir == AxisDirection.up) &&
            scrollable.mounted) {
          final ScrollPosition position = scrollable.position;
          if (position.hasPixels &&
              position.pixels != position.minScrollExtent) {
            position.jumpTo(position.minScrollExtent);
          }
        }
      }
      element.visitChildren(resetElementTree);
    }

    branchContext.visitChildren(resetElementTree);
  }

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      ref.read(expenseDataProvider.notifier).initialize();
      ref.read(adsServiceProvider.notifier).initialize();
      await _maybePromptNotificationPermission();
      await _checkYearTransition();
    });
  }

  Future<void> _checkYearTransition() async {
    if (_yearCheckStarted || !mounted) return;
    final auth = ref.read(authControllerProvider);
    if (auth.account == null) return;
    _yearCheckStarted = true;
    try {
      final String accountKey = ref.read(activeAccountKeyProvider);
      final YearWorkspaceService service = ref.read(
        yearWorkspaceServiceProvider,
      );
      final YearTransitionCheckResult result = await service
          .checkAndPrepareYearTransition(accountKey: accountKey);
      if (result.shouldShowPopup && mounted) {
        await service.markPopupShown(
          accountKey: accountKey,
          year: result.currentYear,
        );
        if (!mounted) return;
        await NewYearTransitionDialog.show(
          context,
          year: result.currentYear,
          queuedOffline: result.cloudQueuedOffline,
        );
      }
    } catch (_) {}
  }

  void _retryPendingYearInit() {
    final auth = ref.read(authControllerProvider);
    if (auth.account == null) return;
    final String accountKey = ref.read(activeAccountKeyProvider);
    unawaited(
      ref
          .read(yearWorkspaceServiceProvider)
          .retryPendingYearInit(accountKey: accountKey),
    );
  }

  Future<void> _maybePromptNotificationPermission() async {
    if (_promptShownThisLaunch || !mounted) return;
    if (!ref.read(autoPromptFirstTimeNotificationsProvider)) return;
    final NotificationSettingsController notifier = ref.read(
      notificationSettingsControllerProvider.notifier,
    );
    NotificationSettingsState notifState = ref.read(
      notificationSettingsControllerProvider,
    );
    if (!notifState.loaded) {
      await notifier.initialize();
      if (!mounted) return;
      notifState = ref.read(notificationSettingsControllerProvider);
    }
    if (!notifState.shouldPromptFirstTime ||
        _promptShownThisLaunch ||
        !mounted) {
      return;
    }
    _promptShownThisLaunch = true;
    await showFirstTimeNotificationPermissionDialog(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SyncStatus>(
      expenseDataProvider.select((ExpenseDataState s) => s.syncStatus),
      (SyncStatus? prev, SyncStatus next) {
        if (prev == SyncStatus.offline && next != SyncStatus.offline) {
          _retryPendingYearInit();
          final AdsServiceState adsState = ref.read(adsServiceProvider);
          if (adsState.status == AdsInitializationStatus.error) {
            ref.read(adsServiceProvider.notifier).initialize();
          }
        }
      },
    );
    final StatefulNavigationShell navigationShell = widget.navigationShell;
    if (navigationShell.currentIndex != 0) {
      _lastHomeBackPressAt = null;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, dynamic _) {
        if (didPop) return;
        unawaited(_handleSystemBack());
      },
      child: ResponsiveBuilder(
        builder:
            (
              BuildContext context,
              BoxConstraints constraints,
              WindowSizeClass sizeClass,
            ) {
              if (sizeClass.isExpanded) {
                final int? railIndex = switch (navigationShell.currentIndex) {
                  0 => 0,
                  1 => 1,
                  2 => null,
                  3 => 2,
                  4 => 3,
                  _ => 0,
                };
                return Scaffold(
                  backgroundColor: context.appColors.pageBackground,
                  body: Row(
                    children: <Widget>[
                      SafeArea(
                        child: LayoutBuilder(
                          builder:
                              (
                                BuildContext context,
                                BoxConstraints railConstraints,
                              ) {
                                return SingleChildScrollView(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight:
                                          railConstraints.maxHeight.isFinite
                                          ? railConstraints.maxHeight
                                          : 0,
                                    ),
                                    child: IntrinsicHeight(
                                      child: NavigationRail(
                                        selectedIndex: railIndex,
                                        labelType: NavigationRailLabelType.all,
                                        onDestinationSelected: (int index) =>
                                            _navigateToBranch(
                                              index < 2 ? index : index + 1,
                                            ),
                                        destinations:
                                            const <NavigationRailDestination>[
                                              NavigationRailDestination(
                                                icon: Icon(Icons.home_outlined),
                                                selectedIcon: Icon(
                                                  Icons.home_rounded,
                                                ),
                                                label: Text('Home'),
                                              ),
                                              NavigationRailDestination(
                                                icon: Icon(
                                                  Icons.receipt_long_outlined,
                                                ),
                                                selectedIcon: Icon(
                                                  Icons.receipt_long_rounded,
                                                ),
                                                label: Text('Journal'),
                                              ),
                                              NavigationRailDestination(
                                                icon: Icon(
                                                  Icons.insights_outlined,
                                                ),
                                                selectedIcon: Icon(
                                                  Icons.insights_rounded,
                                                ),
                                                label: Text('Analytics'),
                                              ),
                                              NavigationRailDestination(
                                                icon: Icon(
                                                  Icons.settings_outlined,
                                                ),
                                                selectedIcon: Icon(
                                                  Icons.settings_rounded,
                                                ),
                                                label: Text('Settings'),
                                              ),
                                            ],
                                        trailing: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 12,
                                          ),
                                          child: FloatingActionButton.small(
                                            key: const ValueKey<String>(
                                              'rail-add',
                                            ),
                                            onPressed: () =>
                                                _navigateToBranch(2),
                                            tooltip: 'Add transaction',
                                            child: const Icon(
                                              Icons.add_rounded,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: Column(
                          children: <Widget>[
                            Expanded(child: navigationShell),
                            const SafeArea(
                              top: false,
                              left: false,
                              right: false,
                              child: AdSlot(
                                key: ValueKey<String>(
                                  'app-shell-bottom-ad-slot',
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

              return Scaffold(
                backgroundColor: context.appColors.pageBackground,
                body: navigationShell,
                bottomNavigationBar: Material(
                  color: context.appColors.card,
                  child: SafeArea(
                    top: false,
                    left: false,
                    right: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        AppBottomNav(
                          selectedIndex: navigationShell.currentIndex,
                          onDestinationSelected: _navigateToBranch,
                          onAdd: () => _navigateToBranch(2),
                          includeBottomSafeArea: false,
                        ),
                        const AdSlot(
                          key: ValueKey<String>('app-shell-bottom-ad-slot'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
      ),
    );
  }

  Future<void> _navigateToBranch(int targetBranch) async {
    if (_handlingBack || !mounted) return;
    final int current = widget.navigationShell.currentIndex;
    if (current == targetBranch) return;
    _handlingBack = true;
    try {
      final bool canLeave = await _canLeaveBranch(current);
      if (!canLeave || !mounted) return;
      widget.navigationShell.goBranch(targetBranch);
      _resetBranchScrollPositions(targetBranch);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (widget.navigationShell.currentIndex == targetBranch) {
          _resetBranchScrollPositions(targetBranch);
        }
      });
      const List<String> branchPaths = <String>[
        '/home',
        '/journal',
        '/add',
        '/analytics',
        '/settings',
      ];
      if (targetBranch >= 0 && targetBranch < branchPaths.length) {
        final String targetPath = branchPaths[targetBranch];
        if (SharedPreferencesCacheManager.allowedRestorableTabs.contains(
          targetPath,
        )) {
          unawaited(
            ref.read(cacheManagerProvider).setLastRestorableTab(targetPath),
          );
        }
      }
    } finally {
      _handlingBack = false;
    }
  }

  Future<bool> _canLeaveBranch(int branch) async {
    if (branch != 2) return true;
    final BackNavigationCoordinator coordinator = ref.read(
      backNavigationCoordinatorProvider,
    );
    final Future<bool> Function()? guard = coordinator.unsavedAddGuard;
    if (guard == null) return true;
    final bool allowLeave = await guard();
    if (!allowLeave || !mounted) return false;
    coordinator.resetUnsavedAddForm?.call();
    return true;
  }

  Future<void> _handleSystemBack() async {
    if (_handlingBack || !mounted) return;
    _handlingBack = true;
    try {
      final int branch = widget.navigationShell.currentIndex;
      if (branch != 0) {
        final bool canLeave = await _canLeaveBranch(branch);
        if (!canLeave || !mounted) return;
        widget.navigationShell.goBranch(0);
        return;
      }

      final DateTime now = ref.read(clockProvider)();
      final DateTime? last = _lastHomeBackPressAt;
      if (last != null && now.difference(last) <= const Duration(seconds: 2)) {
        _lastHomeBackPressAt = null;
        await ref.read(exitAppHandlerProvider)();
        return;
      }

      _lastHomeBackPressAt = now;
      final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
        context,
      );
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('Press back again to exit'),
          duration: Duration(seconds: 2),
        ),
      );
    } finally {
      _handlingBack = false;
    }
  }
}

/// Registers a bottom-navigation branch root subtree with [AppShell] so
/// switching to that tab resets its vertical scroll position(s) to the top.
class TabScrollResetScope extends StatefulWidget {
  const TabScrollResetScope({
    required this.branchIndex,
    required this.child,
    super.key,
  });

  final int branchIndex;
  final Widget child;

  @override
  State<TabScrollResetScope> createState() => _TabScrollResetScopeState();
}

class _TabScrollResetScopeState extends State<TabScrollResetScope> {
  AppShellState? _shell;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final AppShellState? nextShell = AppShell.maybeOf(context);
    if (!identical(_shell, nextShell)) {
      _shell?._unregisterBranchContext(widget.branchIndex, context);
      _shell = nextShell;
      _shell?._registerBranchContext(widget.branchIndex, context);
    } else {
      _shell?._registerBranchContext(widget.branchIndex, context);
    }
  }

  @override
  void didUpdateWidget(covariant TabScrollResetScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchIndex != widget.branchIndex) {
      _shell?._unregisterBranchContext(oldWidget.branchIndex, context);
      _shell?._registerBranchContext(widget.branchIndex, context);
    }
  }

  @override
  void dispose() {
    _shell?._unregisterBranchContext(widget.branchIndex, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
