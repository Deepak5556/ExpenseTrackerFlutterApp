import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../services/ads_service.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.pageBackground,
    appBar: AppBar(title: const Text('Privacy and data')),
    body: ResponsiveListView(
      children: <Widget>[
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const <Widget>[
              SectionHeader(
                title: 'Privacy Policy · Your data stays with you',
                subtitle:
                    'No developer backend server — your Google Sheet is the source of truth.',
                leading: Icon(
                  Icons.privacy_tip_outlined,
                  color: AppColors.brandStart,
                ),
              ),
              SizedBox(height: AppSpacing.x3),
              _PrivacyItem(
                title: 'Spreadsheet access',
                body:
                    'This app requests only Google Drive’s drive.file permission, allowing access solely to workbooks created by or explicitly opened with this app.',
              ),
              _PrivacyItem(
                title: 'Cloud data ownership (No app server)',
                body:
                    'All financial records—transactions, categories, monthly salary, budgets, and currency preferences—live exclusively inside your own Google Sheet. Kanakupillai has no developer server or central database.',
              ),
              _PrivacyItem(
                title: 'On-device storage & cache',
                body:
                    'Device SharedPreferences stores your selected workbook ID, 10-day inactivity session timestamps, reminder notification preferences, and a local JSON read cache for instant startup and offline viewing. Google OAuth tokens are handled directly by Google Sign-In and are never written by the app.',
              ),
              _PrivacyItem(
                title: 'Log out, disconnect & deletion',
                body:
                    'Logging out clears the local session on this device. Disconnecting revokes this app’s Google authorization without modifying your workbook. Deleting a workbook is permitted only for app-created files after typing DELETE.',
              ),
              _PrivacyItem(
                title: 'Advertising & third-party sharing (Phase 12)',
                body:
                    'Your financial records, amounts, and categories are never sent to AdMob, shared, or sold. The app displays a single banner advertisement below the bottom navigation bar using Google Mobile Ads SDK and Google’s User Messaging Platform (UMP) to honor your consent choices.',
              ),
            ],
          ),
        ),
        const _ManageAdConsentCard(),
      ],
    ),
  );
}

class _ManageAdConsentCard extends StatelessWidget {
  const _ManageAdConsentCard();

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (BuildContext context) {
        ProviderContainer? container;
        try {
          container = ProviderScope.containerOf(context, listen: false);
        } catch (_) {
          container = null;
        }
        if (container == null) return const SizedBox.shrink();
        return Consumer(
          builder: (BuildContext context, WidgetRef ref, _) {
            final AdsServiceState adsState = ref.watch(adsServiceProvider);
            if (!adsState.isPrivacyOptionsRequired) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: AppSpacing.x3),
              child: SurfaceCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.tune_rounded,
                    color: AppColors.brandStart,
                  ),
                  title: const Text('Ad privacy & consent preferences'),
                  subtitle: const Text(
                    'Review or update your Google UMP consent choices.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => ref
                      .read(adsServiceProvider.notifier)
                      .showPrivacyOptionsForm(),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PrivacyItem extends StatelessWidget {
  const _PrivacyItem({required this.title, required this.body});
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.x3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: AppSpacing.x1),
        Text(
          body,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    ),
  );
}
