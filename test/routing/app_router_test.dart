import 'package:expense_journal_budget/routing/app_router.dart';
import 'package:expense_journal_budget/routing/app_shell.dart';
import 'package:expense_journal_budget/features/analytics/presentation/analytics_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });
  testWidgets('five destinations open their own pages and keep tab state', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    final router = createAppRouter();
    addTearDown(router.dispose);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    expect(find.text('MONTHLY BALANCE'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Expense Journal'), findsOneWidget);

    await tester.enterText(find.byType(EditableText).first, 'groceries');
    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      'groceries',
    );

    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
    await tester.pumpAndSettle();
    expect(find.text('Add expense'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-3')));
    await tester.pumpAndSettle();
    expect(find.byType(AnalyticsScreen), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('transaction detail and edit routes keep the transaction ID', (
    WidgetTester tester,
  ) async {
    final router = createAppRouter(initialLocation: '/transaction/tx-123/edit');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit transaction'), findsOneWidget);
    expect(find.textContaining('tx-123'), findsOneWidget);
  });

  testWidgets(
    'switching bottom navigation tabs resets vertical scroll positions to top without losing tab state',
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 560);
      final GoRouter router = createAppRouter();
      addTearDown(router.dispose);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();

      // Scroll Home tab down cleanly.
      final ScrollableState homeScrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      homeScrollable.position.jumpTo(150);
      await tester.pump();
      expect(homeScrollable.position.pixels, greaterThan(0));

      // Switch to Settings tab, scroll down, switch away and back -> must open at top (0.0).
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      final ScrollableState settingsScrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        ).first,
      );
      settingsScrollable.position.jumpTo(320);
      await tester.pump();
      expect(settingsScrollable.position.pixels, greaterThan(0));

      // Tap Home tab -> Home opens from the very top (0.0), not 150!
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-0')));
      await tester.pumpAndSettle();
      expect(homeScrollable.position.pixels, 0.0);

      // Tap Settings tab again -> Settings opens from the very top (0.0), not 320!
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-4')));
      await tester.pumpAndSettle();
      expect(settingsScrollable.position.pixels, 0.0);

      // Visit Add tab and scroll down, then switch to Journal and back to Add.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
      await tester.pumpAndSettle();
      final ScrollableState addScrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      addScrollable.position.jumpTo(240);
      await tester.pump();
      expect(addScrollable.position.pixels, greaterThan(0));

      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, 'rent');

      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-add')));
      await tester.pumpAndSettle();
      expect(addScrollable.position.pixels, 0.0);

      // Return to Journal -> Journal preserves search query AND opens at top (0.0).
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'rent',
      );
      final ScrollableState journalScrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('journal-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(journalScrollable.position.pixels, 0.0);
    },
  );

  testWidgets(
    'TabScrollResetScope resets outer and nested vertical scroll views while preserving horizontal scroll',
    (WidgetTester tester) async {
      final ScrollController outerVertical = ScrollController();
      final ScrollController nestedVertical = ScrollController();
      final ScrollController horizontal = ScrollController();
      addTearDown(outerVertical.dispose);
      addTearDown(nestedVertical.dispose);
      addTearDown(horizontal.dispose);

      final GoRouter router = GoRouter(
        initialLocation: '/tab0',
        routes: <RouteBase>[
          StatefulShellRoute.indexedStack(
            builder: (
              BuildContext context,
              GoRouterState state,
              StatefulNavigationShell navigationShell,
            ) => AppShell(navigationShell: navigationShell),
            branches: <StatefulShellBranch>[
              StatefulShellBranch(
                routes: <RouteBase>[
                  GoRoute(
                    path: '/tab0',
                    builder: (BuildContext context, GoRouterState state) =>
                        TabScrollResetScope(
                          branchIndex: 0,
                          child: ListView(
                            controller: outerVertical,
                            children: <Widget>[
                              SizedBox(
                                height: 80,
                                child: ListView(
                                  controller: horizontal,
                                  scrollDirection: Axis.horizontal,
                                  children: const <Widget>[
                                    SizedBox(width: 1400),
                                  ],
                                ),
                              ),
                              SizedBox(
                                height: 240,
                                child: ListView(
                                  controller: nestedVertical,
                                  children: const <Widget>[
                                    SizedBox(height: 800),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 900),
                            ],
                          ),
                        ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: <RouteBase>[
                  GoRoute(
                    path: '/tab1',
                    builder: (BuildContext context, GoRouterState state) =>
                        const TabScrollResetScope(
                          branchIndex: 1,
                          child: SizedBox(height: 400, child: Text('Tab 1')),
                        ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();

      outerVertical.jumpTo(180);
      nestedVertical.jumpTo(140);
      horizontal.jumpTo(120);
      await tester.pump();

      expect(outerVertical.offset, 180);
      expect(nestedVertical.offset, 140);
      expect(horizontal.offset, 120);

      // Switch to Tab 1 via bottom nav, then back to Tab 0.
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('bottom-nav-0')));
      await tester.pumpAndSettle();

      expect(outerVertical.offset, 0.0);
      expect(nestedVertical.offset, 0.0);
      expect(horizontal.offset, 120.0);
    },
  );
}
