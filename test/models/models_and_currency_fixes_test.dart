import 'package:expense_journal_budget/core/widgets/ad_slot.dart';
import 'package:expense_journal_budget/features/dashboard/presentation/home_screen.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/settings/presentation/budgets_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/profile_screen.dart';
import 'package:expense_journal_budget/models/category_model.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/models/user_settings_model.dart';
import 'package:expense_journal_budget/services/ads_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

class _SeededDataController extends ExpenseDataController {
  _SeededDataController(this._initial);

  final ExpenseDataState _initial;

  @override
  ExpenseDataState build() {
    super.build();
    return _initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh({bool force = true}) async {}
}

class _ThrowingBannerHandle implements BannerAdHandle {
  int disposeCalls = 0;

  @override
  double get widthDp => 320;

  @override
  double get heightDp => 50;

  @override
  Future<void> load() =>
      Future<void>.error(StateError('Platform load failure'));

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }

  @override
  Widget buildWidget() => const SizedBox.shrink();
}

class _ThrowingAdsBackend implements AdsBackend {
  final _ThrowingBannerHandle handle = _ThrowingBannerHandle();

  @override
  bool get isSupportedPlatform => true;

  @override
  Future<bool> requestConsentAndCheckCanRequestAds({
    List<String> testDeviceIds = const <String>[],
  }) async => true;

  @override
  Future<bool> isPrivacyOptionsRequired() async => false;

  @override
  Future<void> showPrivacyOptionsForm() async {}

  @override
  Future<void> initializeSdk({
    List<String> testDeviceIds = const <String>[],
  }) async {}

  @override
  Future<AdSize?> getAdaptiveBannerSize(int widthDp) async => AdSize.banner;

  @override
  BannerAdHandle createBannerAd({
    required String adUnitId,
    required AdSize size,
    required void Function() onLoaded,
    required void Function(String message) onFailed,
  }) => handle;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  group('Model serialization & equality', () {
    test('CategoryModel round-trips Google Sheets row cleanly', () {
      const CategoryModel original = CategoryModel(
        id: 'cat-custom',
        name: 'Travel & Fuel',
        type: 'expense',
        isActive: false,
        monthlyBudgetMinor: 450000,
      );
      final CategoryModel restored = CategoryModel.fromSheetRow(
        original.toSheetRow(),
      );
      expect(restored, original);
      expect(restored.hashCode, original.hashCode);
      expect(restored.copyWith(isActive: true).isActive, isTrue);
    });

    test('UserSettingsModel parses key-value worksheet rows cleanly', () {
      final UserSettingsModel parsed = UserSettingsModel.fromRows(
        const <List<Object?>>[
          <Object?>['key', 'value'],
          <Object?>['schemaVersion', 1],
          <Object?>['setupCompleted', 'true'],
          <Object?>['setupMonth', '2026-12'],
          <Object?>['monthlySalary', '75000'],
          <Object?>['monthlyBudget', '30000'],
          <Object?>['currency', 'USD'],
          <Object?>['displayName', 'Deepak'],
          <Object?>['defaultMonth', '2026-12'],
        ],
      );

      expect(parsed.schemaVersion, 1);
      expect(parsed.setupCompleted, isTrue);
      expect(parsed.currency, 'USD');
      expect(parsed.displayName, 'Deepak');
      expect(parsed.monthlySalary, 75000);
      expect(parsed.monthlyBudget, 30000);
      expect(parsed.toSheetRows()['currency'], 'USD');
      expect(parsed, parsed.copyWith(displayName: 'Deepak'));
    });
  });

  group('Currency display consistency & AdSlot error recovery', () {
    testWidgets(
      'HomeScreen CategorySummary and BudgetsScreen honor non-INR currency',
      (WidgetTester tester) async {
        final DateTime now = DateTime.now();
        final ExpenseDataState usdState = ExpenseDataState(
          initialized: true,
          hasLoadedOnce: true,
          spreadsheetId: 'sheet-usd',
          spreadsheetName: 'USD Ledger',
          accountName: 'Google Account Name',
          accountEmail: 'user@example.com',
          categories: const <ExpenseCategory>[
            ExpenseCategory(
              id: 'cat-food',
              name: 'Food',
              type: 'expense',
              monthlyBudgetMinor: 10000,
            ),
          ],
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx-usd-1',
              type: TransactionType.expense,
              title: 'Lunch',
              amountMinor: 2500,
              categoryId: 'cat-food',
              categoryName: 'Food',
              occurredAt: now,
            ),
          ],
          settings: const <String, String>{
            'currency': 'USD',
            'displayName': 'Deepak',
            'salaryMinor': '500000',
          },
          budgets: <String, int>{
            '${now.year}-${now.month.toString().padLeft(2, '0')}|cat-food':
                10000,
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _SeededDataController(usdState),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: HomeScreen())),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Category spend'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Total \$25'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _SeededDataController(usdState),
              ),
            ],
            child: const MaterialApp(home: BudgetsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('\$25 / \$100'), findsOneWidget);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              expenseDataProvider.overrideWith(
                () => _SeededDataController(usdState),
              ),
            ],
            child: const MaterialApp(home: ProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Deepak'), findsOneWidget);
        expect(find.text('user@example.com'), findsOneWidget);
      },
    );

    testWidgets('AdSlot recovers cleanly and hides if handle.load() throws', (
      WidgetTester tester,
    ) async {
      final _ThrowingAdsBackend backend = _ThrowingAdsBackend();
      final ProviderContainer container = ProviderContainer(
        overrides: [adsBackendProvider.overrideWithValue(backend)],
      );
      addTearDown(container.dispose);

      await container.read(adsServiceProvider.notifier).initialize();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: AdSlot(
                maxRetries: 0,
                retryDelayBuilder: (_) => Duration.zero,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(backend.handle.disposeCalls, greaterThanOrEqualTo(1));
      expect(find.byKey(const Key('ad-slot-loaded')), findsNothing);
      expect(find.byKey(const Key('ad-slot-loading')), findsNothing);
    });
  });
}
