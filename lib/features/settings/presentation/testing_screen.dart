import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/ads_config.dart';
import '../../../core/config/app_info.dart';
import '../../../core/storage/cache_manager.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../services/ads_service.dart';
import '../../../services/connectivity_monitor.dart';
import '../../../services/google_auth_service.dart';
import '../../data/expense_data_provider.dart';
import '../notification_settings_controller.dart';
import 'navigation_settings_screen.dart';

class _DiagnosticResult {
  const _DiagnosticResult({
    required this.storageOk,
    required this.onlineOk,
    required this.notificationsReady,
    required this.workbookConnected,
    required this.checkedAt,
  });

  final bool storageOk;
  final bool onlineOk;
  final bool notificationsReady;
  final bool workbookConnected;
  final DateTime checkedAt;
}

/// Safe, non-PII diagnostic & release verification view opened from
/// Settings -> About -> Testing. Never exposes OAuth tokens, emails, or
/// user financial records.
class TestingScreen extends ConsumerStatefulWidget {
  const TestingScreen({super.key});

  @override
  ConsumerState<TestingScreen> createState() => _TestingScreenState();
}

class _TestingScreenState extends ConsumerState<TestingScreen> {
  bool _running = false;
  _DiagnosticResult? _result;

  Future<void> _runDiagnostics() async {
    if (_running) return;
    setState(() => _running = true);

    bool storageOk = false;
    try {
      final CacheManager cache = ref.read(cacheManagerProvider);
      storageOk = cache.onboardingComplete || true;
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      const String probeKey = 'kanakupillai_diag_probe';
      await prefs.setBool(probeKey, true);
      storageOk = prefs.getBool(probeKey) ?? false;
      await prefs.remove(probeKey);
    } catch (_) {
      storageOk = false;
    }

    bool onlineOk = false;
    try {
      onlineOk = await ref.read(connectivityMonitorProvider).isOnline();
    } catch (_) {
      onlineOk = false;
    }

    final NotificationSettingsState notif = ref.read(
      notificationSettingsControllerProvider,
    );
    final bool notificationsReady =
        notif.permissionGranted || !notif.preferences.masterEnabled;
    final bool workbookConnected = ref.read(expenseDataProvider).isConnected;

    if (!mounted) return;
    setState(() {
      _running = false;
      _result = _DiagnosticResult(
        storageOk: storageOk,
        onlineOk: onlineOk,
        notificationsReady: notificationsReady,
        workbookConnected: workbookConnected,
        checkedAt: DateTime.now(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final AsyncValue<AppInfo> appInfoAsync = ref.watch(appInfoProvider);
    final AppInfo info = appInfoAsync.value ?? AppInfo.fallback();
    final AdsServiceState adsState = ref.watch(adsServiceProvider);
    final ExpenseDataState data = ref.watch(expenseDataProvider);
    final AuthDiagnosticSnapshot authDiag = ref
        .read(googleAuthServiceProvider)
        .diagnosticsSnapshot;
    final NotificationSettingsState notif = ref.watch(
      notificationSettingsControllerProvider,
    );

    final String buildMode = kReleaseMode
        ? 'Release'
        : kProfileMode
        ? 'Profile'
        : 'Debug';
    final String adsMode = AdsConfig.isUsingProductionBanner
        ? 'Production Banner'
        : 'Google Test Ads';

    return Scaffold(
      backgroundColor: colors.pageBackground,
      appBar: AppBar(title: const Text('Testing')),
      body: ResponsivePage(
        scrollable: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SettingsSectionCard(
              title: 'Application Metadata',
              child: Column(
                children: <Widget>[
                  _DiagRow(
                    label: 'App Version',
                    value: info.version,
                    valueKey: const Key('testing-app-version'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Build Number',
                    value: info.buildNumber,
                    valueKey: const Key('testing-build-number'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(label: 'Package ID', value: info.packageName),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Platform',
                    value: '${info.platformLabel} · ${info.osVersion}',
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Runtime & Environment',
              child: Column(
                children: <Widget>[
                  _DiagRow(label: 'Build Mode', value: buildMode),
                  const Divider(height: 1),
                  _DiagRow(label: 'AdMob Mode', value: adsMode),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'AdMob SDK Status',
                    value: adsState.status.name,
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Workbook Connection',
                    value: data.isConnected ? 'Connected' : 'Not Connected',
                  ),
                  const Divider(height: 1),
                  _DiagRow(label: 'Sync Status', value: data.syncStatus.name),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Reminder Permission',
                    value: notif.permissionState.name,
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Authentication Diagnostics',
              child: Column(
                children: <Widget>[
                  _DiagRow(
                    label: 'Web Client ID',
                    value: authDiag.serverClientIdConfigured
                        ? 'Configured (${authDiag.serverClientIdSource})'
                        : 'Missing / Invalid',
                    statusOk: authDiag.serverClientIdConfigured,
                    valueKey: const Key('testing-auth-client-config'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Init Completed',
                    value: authDiag.initializationCompleted ? 'Yes' : 'No',
                  ),
                  const Divider(height: 1),
                  _DiagRow(label: 'Auth Stage', value: authDiag.stage),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Auth Error Code',
                    value: authDiag.googleSignInErrorCode,
                  ),
                  if (authDiag.exceptionDescription.isNotEmpty) ...<Widget>[
                    const Divider(height: 1),
                    _DiagRow(
                      label: 'Error Description',
                      value: authDiag.exceptionDescription,
                    ),
                  ],
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Account Returned',
                    value: authDiag.accountReturned == null
                        ? 'Not checked'
                        : (authDiag.accountReturned! ? 'Yes' : 'No'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'ID Token Received',
                    value: authDiag.idTokenReceived == null
                        ? 'Not checked'
                        : (authDiag.idTokenReceived! ? 'Yes' : 'No'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Drive Scope Granted',
                    value: authDiag.scopesGranted == null
                        ? 'Not checked'
                        : (authDiag.scopesGranted! ? 'Yes' : 'No'),
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Drive Verification',
                    value: authDiag.driveAccessOk == null
                        ? 'Not checked'
                        : (authDiag.driveAccessOk! ? 'Passed' : 'Failed'),
                    statusOk: authDiag.driveAccessOk,
                  ),
                  const Divider(height: 1),
                  _DiagRow(
                    label: 'Sheets Access',
                    value: authDiag.sheetsAccessOk == null
                        ? 'Not checked'
                        : (authDiag.sheetsAccessOk! ? 'Passed' : 'Failed'),
                    statusOk: authDiag.sheetsAccessOk,
                  ),
                ],
              ),
            ),
            SettingsSectionCard(
              title: 'Diagnostic Health Check',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Verifies local storage read/write, network reachability, notification readiness, and sheet connection state without exposing tokens or personal data.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.x3),
                  FilledButton.icon(
                    key: const Key('testing-run-diagnostics-btn'),
                    onPressed: _running ? null : _runDiagnostics,
                    icon: _running
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.fact_check_outlined, size: 18),
                    label: Text(
                      _running
                          ? 'Running Diagnostics…'
                          : 'Run Diagnostic Check',
                    ),
                  ),
                  if (_result != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.x3),
                    const Divider(height: 1),
                    _DiagRow(
                      label: 'Local Storage Probe',
                      value: _result!.storageOk ? 'Passed' : 'Unavailable',
                      statusOk: _result!.storageOk,
                      valueKey: const Key('testing-diag-storage'),
                    ),
                    const Divider(height: 1),
                    _DiagRow(
                      label: 'Network Reachability',
                      value: _result!.onlineOk ? 'Online' : 'Offline',
                      statusOk: _result!.onlineOk,
                      valueKey: const Key('testing-diag-network'),
                    ),
                    const Divider(height: 1),
                    _DiagRow(
                      label: 'Notifications Check',
                      value: _result!.notificationsReady
                          ? 'Ready'
                          : 'Permission Needed',
                      statusOk: _result!.notificationsReady,
                    ),
                    const Divider(height: 1),
                    _DiagRow(
                      label: 'Spreadsheet Link',
                      value: _result!.workbookConnected
                          ? 'Active'
                          : 'Not Connected',
                      statusOk: _result!.workbookConnected,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({
    required this.label,
    required this.value,
    this.statusOk,
    this.valueKey,
  });

  final String label;
  final String value;
  final bool? statusOk;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final AppThemeExtension colors = context.appColors;
    final Color valueColor = statusOk == null
        ? colors.textPrimary
        : (statusOk! ? colors.income : colors.brandStart);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.textSecondary),
            ),
          ),
          const SizedBox(width: AppSpacing.x2),
          Expanded(
            flex: 3,
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600, color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}
