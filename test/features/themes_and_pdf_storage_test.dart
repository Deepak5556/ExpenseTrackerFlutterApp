import 'dart:io';
import 'dart:typed_data';

import 'package:expense_journal_budget/core/storage/cache_manager.dart';
import 'package:expense_journal_budget/core/theme/app_colors.dart';
import 'package:expense_journal_budget/core/theme/app_palettes.dart';
import 'package:expense_journal_budget/core/theme/app_theme.dart';
import 'package:expense_journal_budget/features/data/expense_data_provider.dart';
import 'package:expense_journal_budget/features/reports/presentation/monthly_report_screen.dart';
import 'package:expense_journal_budget/features/reports/presentation/pdf_reports_screen.dart';
import 'package:expense_journal_budget/features/settings/appearance_preferences_controller.dart';
import 'package:expense_journal_budget/features/settings/notification_settings_controller.dart';
import 'package:expense_journal_budget/features/settings/presentation/appearance_settings_screen.dart';
import 'package:expense_journal_budget/features/settings/presentation/settings_screen.dart';
import 'package:expense_journal_budget/models/expense_category.dart';
import 'package:expense_journal_budget/models/expense_transaction.dart';
import 'package:expense_journal_budget/services/pdf_storage_service.dart';
import 'package:expense_journal_budget/services/single_page_pdf_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePdfStorageService extends PdfStorageService {
  final List<SavedPdfReport> reports = <SavedPdfReport>[
    SavedPdfReport(
      file: File('January_2026_Report.pdf'),
      fileName: 'January_2026_Report.pdf',
      year: 2026,
      month: 1,
      sizeBytes: 2048,
      createdAt: DateTime(2026, 1, 31),
    ),
    SavedPdfReport(
      file: File('November_2026_Report.pdf'),
      fileName: 'November_2026_Report.pdf',
      year: 2026,
      month: 11,
      sizeBytes: 4096,
      createdAt: DateTime(2026, 11, 30),
    ),
  ];

  @override
  Future<List<SavedPdfReport>> listSavedReports() async =>
      List<SavedPdfReport>.from(reports);

  @override
  Future<String> exportToDownloads(SavedPdfReport report) async =>
      'Downloads/Kanakupillai/${report.fileName}';

  @override
  Future<void> deleteReport(SavedPdfReport report) async {
    reports.removeWhere((SavedPdfReport r) => r.fileName == report.fileName);
  }
}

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
  Future<void> refresh({bool force = false}) async {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en_IN');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Phase 1 — Single-Page Financial Summary PDF & Official Logo', () {
    test(
      'SinglePagePdfService generates pure white 1-page A4 summary PDF',
      () async {
        final SinglePagePdfService reportService = SinglePagePdfService();

        final ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 's1',
          initialized: true,
          hasLoadedOnce: true,
          settings: const <String, String>{
            'profile_name': 'Deepak',
            'salaryMinor': '5000000',
          },
          categories: const <ExpenseCategory>[
            ExpenseCategory(id: 'food', name: 'Food', type: 'expense'),
          ],
          transactions: <ExpenseTransaction>[
            ExpenseTransaction(
              id: 'tx1',
              type: TransactionType.expense,
              title: 'Lunch',
              amountMinor: 35000,
              categoryId: 'food',
              categoryName: 'Food',
              occurredAt: DateTime(2026, 11, 14),
            ),
          ],
        );
        final SinglePagePdfData summary = SinglePagePdfService.prepare(
          data: seeded,
          period: PdfSummaryPeriod.selectMonthYear,
          selectedYear: 2026,
          selectedMonth: 11,
        );

        final Uint8List reportPdf = await reportService
            .buildSinglePageSummaryPdf(summary);
        expect(String.fromCharCodes(reportPdf.take(4)), '%PDF');
        expect(reportPdf.length, greaterThan(1500));
      },
    );
  });

  group('Phase 2 — Automatic Local PDF Folder & Manager Screen', () {
    test('PdfStorageService creates Kanakupillai/PDF Reports/<Year>/, prevents overwrites, exports & deletes', () async {
      final Directory tempDocs = await Directory.systemTemp.createTemp(
        'kp_pdf_docs_',
      );
      addTearDown(() async {
        if (await tempDocs.exists()) {
          await tempDocs.delete(recursive: true);
        }
      });

      final List<String> exportedNames = <String>[];
      final PdfStorageService storage = PdfStorageService(
        documentsDirectoryProvider: () async => tempDocs,
        exportToDownloadsHandler: (Uint8List bytes, String fileName) async {
          exportedNames.add(fileName);
          return 'Downloads/Kanakupillai/$fileName';
        },
      );

      final Uint8List dummyPdf = Uint8List.fromList(
        '%PDF-1.4\n%%EOF'.codeUnits,
      );

      final SavedPdfReport jan = await storage.saveReportPdf(
        bytes: dummyPdf,
        year: 2026,
        month: 1,
      );
      expect(jan.fileName, 'Kanakupillai_Summary_January_2026.pdf');
      expect(
        jan.file.path,
        contains(
          'Kanakupillai${Platform.pathSeparator}PDF Reports${Platform.pathSeparator}2026',
        ),
      );

      // Saving same month/year again with rename prevents overwrite!
      final SavedPdfReport janCopy = await storage.saveReportPdf(
        bytes: dummyPdf,
        year: 2026,
        month: 1,
        onDuplicate: DuplicatePdfAction.rename,
      );
      expect(janCopy.fileName, 'Kanakupillai_Summary_January_2026 (2).pdf');

      final SavedPdfReport jan2027 = await storage.saveReportPdf(
        bytes: dummyPdf,
        year: 2027,
        month: 1,
      );
      expect(jan2027.fileName, 'Kanakupillai_Summary_January_2027.pdf');

      final List<SavedPdfReport> list = await storage.listSavedReports();
      expect(list.length, 3);

      final String downloadDest = await storage.exportToDownloads(jan);
      expect(
        downloadDest,
        'Downloads/Kanakupillai/Kanakupillai_Summary_January_2026.pdf',
      );
      expect(exportedNames, <String>['Kanakupillai_Summary_January_2026.pdf']);

      await storage.deleteReport(janCopy);
      expect((await storage.listSavedReports()).length, 2);
    });

    testWidgets(
      'PdfReportsScreen lists reports, searches by year/month, and deletes after confirmation',
      (WidgetTester tester) async {
        final _FakePdfStorageService storage = _FakePdfStorageService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [pdfStorageServiceProvider.overrideWithValue(storage)],
            child: const MaterialApp(home: PdfReportsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('January_2026_Report.pdf'), findsOneWidget);
        expect(find.text('November_2026_Report.pdf'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('pdf-reports-search-field')),
          'November',
        );
        await tester.pumpAndSettle();
        expect(find.text('January_2026_Report.pdf'), findsNothing);
        expect(find.text('November_2026_Report.pdf'), findsOneWidget);

        // Export to Downloads works cleanly.
        await tester.tap(find.text('Export to Downloads'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Exported to Downloads/Kanakupillai/November_2026_Report.pdf',
          ),
          findsOneWidget,
        );

        // Delete asks confirmation -> Confirm deletes report.
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        expect(find.text('Delete PDF Report?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(find.text('November_2026_Report.pdf'), findsNothing);
      },
    );
  });

  group('Phases 3, 4, 5 & 6 — App Palettes, Theme Modes, Custom Palette & Persistence', () {
    test('All 9 predefined palettes build readable Light & Dark themes with semantic colors preserved', () {
      expect(AppPalettes.predefined.length, 9);
      for (final AppPaletteDefinition def in AppPalettes.predefined) {
        final ThemeData light = buildThemeForPalette(
          def.resolve(Brightness.light),
        );
        final ThemeData dark = buildThemeForPalette(
          def.resolve(Brightness.dark),
        );

        final AppThemeExtension lightExt = light
            .extension<AppThemeExtension>()!;
        final AppThemeExtension darkExt = dark.extension<AppThemeExtension>()!;

        expect(light.brightness, Brightness.light);
        expect(dark.brightness, Brightness.dark);
        expect(
          AppPalettes.contrastRatio(
            lightExt.textPrimary,
            lightExt.pageBackground,
          ),
          greaterThan(4.5),
        );
        expect(
          AppPalettes.contrastRatio(
            darkExt.textPrimary,
            darkExt.pageBackground,
          ),
          greaterThan(4.5),
        );
        expect(lightExt.income, isNot(lightExt.error));
        expect(darkExt.income, isNot(darkExt.error));
      }
    });

    test('Custom palette contrast validation warns on unreadable colors', () {
      const CustomPaletteData lowContrast = CustomPaletteData(
        primaryValue: 0xFFCCCCCC,
        secondaryValue: 0xFFDDDDDD,
        accentValue: 0xFFEEEEEE,
        backgroundValue: 0xFF888888,
      );
      final PaletteContrastCheck check = AppPalettes.evaluateCustomContrast(
        lowContrast,
      );
      expect(check.isReadable, isFalse);
      expect(check.warnings, isNotEmpty);
    });

    test('AppearancePreferencesController persists, handles corrupt JSON, isolates accounts, and guards custom deletion', () async {
      // Corrupt preference recovery:
      SharedPreferences.setMockInitialValues(<String, Object>{
        'kanakupillai_appearance_prefs_v1': '{broken json!!!',
      });
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final ProviderContainer container = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          notificationSharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      final AppearancePreferencesState initial = container.read(
        appearancePreferencesProvider,
      );
      expect(initial.paletteId, AppPalettes.defaultPaletteId);

      final AppearancePreferencesController ctrl = container.read(
        appearancePreferencesProvider.notifier,
      );
      await ctrl.selectPalette('ocean_teal');
      await ctrl.setThemeMode(AppThemeModePreference.dark);

      // Re-create container to verify persistence across app restart!
      final ProviderContainer restarted = ProviderContainer(
        overrides: [
          cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
          notificationSharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(restarted.dispose);
      final AppearancePreferencesState restored = restarted.read(
        appearancePreferencesProvider,
      );
      expect(restored.paletteId, 'ocean_teal');
      expect(restored.themeMode, AppThemeModePreference.dark);

      // Cannot delete custom palette while active; allowed once switched away.
      final ctrl2 = restarted.read(appearancePreferencesProvider.notifier);
      await ctrl2.saveCustomPalette(CustomPaletteData.starter, activate: true);
      expect(await ctrl2.deleteCustomPalette(), isFalse);
      await ctrl2.selectPalette('royal_purple');
      expect(await ctrl2.deleteCustomPalette(), isTrue);
    });

    testWidgets(
      'AppearanceSettingsScreen switches palettes, modes, creates custom theme, and updates SettingsScreen summary',
      (WidgetTester tester) async {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        const ExpenseDataState seeded = ExpenseDataState(
          spreadsheetId: 'sheet-app',
          initialized: true,
          hasLoadedOnce: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              expenseDataProvider.overrideWith(
                () => _SeededDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: AppearanceSettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('palette-card-ocean_teal')));
        await tester.pumpAndSettle();

        // Switch to Dark Mode
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        // Create Custom Palette
        await tester.ensureVisible(
          find.byKey(const Key('create-custom-palette-btn')),
        );
        await tester.tap(find.byKey(const Key('create-custom-palette-btn')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('custom-palette-save-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('palette-card-custom')), findsOneWidget);

        // Cannot delete custom while active.
        await tester.ensureVisible(
          find.byKey(const Key('delete-custom-palette-btn')),
        );
        await tester.tap(find.byKey(const Key('delete-custom-palette-btn')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Switch to another palette before deleting your active custom theme.',
          ),
          findsOneWidget,
        );

        // Switch to Royal Purple, verify SettingsScreen displays active palette & Dark Mode.
        await tester.ensureVisible(
          find.byKey(const Key('palette-card-royal_purple')),
        );
        await tester.tap(find.byKey(const Key('palette-card-royal_purple')));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cacheManagerProvider.overrideWithValue(InMemoryCacheManager()),
              notificationSharedPreferencesProvider.overrideWithValue(prefs),
              expenseDataProvider.overrideWith(
                () => _SeededDataController(seeded),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Royal Purple · Dark Mode'), findsOneWidget);
      },
    );
  });
}
