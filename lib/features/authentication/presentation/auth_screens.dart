import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/app_error_handler.dart';
import '../../../core/errors/auth_failure.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_tokens.dart';
import '../../../core/widgets/app_error_widgets.dart';
import '../../../core/widgets/design_system_widgets.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/utils/window_size_class.dart';
import '../../../services/google_auth_service.dart';
import '../../data/expense_data_provider.dart';
import '../../data/spreadsheet_connection_provider.dart';
import '../auth_controller.dart';
import '../auth_state.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.value = 1;
    } else if (_animation.status == AnimationStatus.dismissed) {
      _animation.forward();
    }
  }

  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _animation,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: BoxDecoration(gradient: context.appColors.brandGradient),
      child: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.88, end: 1).animate(_fade),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      context.responsiveValue(compact: 24, medium: 28),
                    ),
                    child: Image.asset(
                      'assets/logo/AppFlashScreen.png',
                      width: context.responsiveValue(compact: 110, medium: 130),
                      height: context.responsiveValue(
                        compact: 110,
                        medium: 130,
                      ),
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => WalletMark(
                        size: context.responsiveValue(compact: 66, medium: 76),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Kanakupillai',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: context.responsiveValue(
                        compact: 20,
                        medium: 22,
                      ),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Your money, clearly in view',
                    style: TextStyle(
                      color: AppColors.onGradientSecondary,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pages = PageController();
  int _page = 0;
  static const List<(String, String)> _slides = <(String, String)>[
    ('Track every rupee', 'Add expenses and income in a few simple taps.'),
    (
      'Your data stays in your Google Sheet',
      'Your journal lives in your own Google Drive.',
    ),
    ('See where it goes', 'Clear monthly and category insights help you plan.'),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(authControllerProvider.notifier).completeOnboarding();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: context.appColors.brandGradient),
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _finish,
                  child: const Text(
                    'Skip',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: _slides.length,
                  onPageChanged: (int value) => setState(() => _page = value),
                  itemBuilder: (BuildContext context, int index) => Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.windowSizeClass.pagePadding,
                      12,
                      context.windowSizeClass.pagePadding,
                      20,
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(maxWidth: 390),
                              height: context.responsiveValue(
                                compact: 220,
                                medium: 260,
                                expanded: 300,
                              ),
                              padding: const EdgeInsets.all(AppSpacing.x6),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.card,
                                ),
                                boxShadow: AppShadows.card,
                              ),
                              child: _OnboardingIllustration(index: index),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              _slides[index].$1,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _slides[index].$2,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    color: AppColors.onGradientSecondary,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List<Widget>.generate(
                  _slides.length,
                  (int index) => AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AppMotion.stateChange,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: _page == index ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _page == index ? Colors.white : Colors.white54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
                child: SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.brandStart,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: _page == _slides.length - 1
                        ? _finish
                        : () => _pages.nextPage(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : AppMotion.page,
                            curve: Curves.easeOutCubic,
                          ),
                    child: Text(
                      _page == _slides.length - 1 ? 'Get started' : 'Continue',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingIllustration extends StatelessWidget {
  const _OnboardingIllustration({required this.index});
  final int index;
  @override
  Widget build(BuildContext context) {
    if (index == 0) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _MiniBar(height: 72),
                SizedBox(width: 14),
                _MiniBar(height: 116),
                SizedBox(width: 14),
                _MiniBar(height: 88),
                SizedBox(width: 14),
                _MiniBar(height: 142),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              '₹ 12,480.52',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: context.appColors.textPrimary,
              ),
            ),
          ],
        ),
      );
    }
    if (index == 1) {
      return Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.appColors.incomeSurface,
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.table_chart_rounded,
                  color: context.appColors.income,
                  size: 48,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your Google Sheet',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                const _SheetLine(),
                const _SheetLine(),
                const _SheetLine(),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 190,
          height: 190,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              SizedBox(
                width: 180,
                height: 180,
                child: CircularProgressIndicator(
                  value: 0.76,
                  strokeWidth: 25,
                  backgroundColor: context.appColors.border,
                  color: context.appColors.accentOrange,
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'THIS MONTH',
                    style: TextStyle(
                      color: context.appColors.labels,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    '₹ 8,420',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 21),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBar extends StatelessWidget {
  const _MiniBar({required this.height});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: height,
    decoration: BoxDecoration(
      gradient: AppColors.brandGradient,
      borderRadius: BorderRadius.circular(AppRadius.tile),
    ),
  );
}

class _SheetLine extends StatelessWidget {
  const _SheetLine();
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 7),
    width: 180,
    height: 9,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState state = ref.watch(authControllerProvider);
    final AuthController controller = ref.read(authControllerProvider.notifier);
    final AuthFailure? failure = switch (state) {
      AuthSignedOut(:final failure) => failure,
      AuthNeedsAuthorization(:final failure) => failure,
      _ => null,
    };
    final bool isAuthorization = state is AuthNeedsAuthorization;
    final AuthDiagnosticSnapshot? diagnostic = failure == null
        ? null
        : ref.read(googleAuthServiceProvider).diagnosticsSnapshot;

    return Scaffold(
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isLandscape = constraints.maxWidth > constraints.maxHeight;
          if (isLandscape) {
            return Row(
              children: <Widget>[
                Expanded(
                  flex: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: context.appColors.brandGradient,
                    ),
                    child: SafeArea(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(AppSpacing.x6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const WalletMark(size: 60),
                              const SizedBox(height: 16),
                              Text(
                                'Kanakupillai',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.headlineSmall
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'A clearer view of every rupee.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(
                                      color: AppColors.onGradientSecondary,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Container(
                    color: context.appColors.card,
                    child: SafeArea(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 20,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: _LoginForm(
                              isAuthorization: isAuthorization,
                              failure: failure,
                              diagnostic: diagnostic,
                              state: state,
                              controller: controller,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  children: <Widget>[
                    Expanded(
                      flex: 5,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: context.appColors.brandGradient,
                        ),
                        child: SafeArea(
                          bottom: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.x6),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const WalletMark(size: 70),
                                  const SizedBox(height: 20),
                                  Text(
                                    'Kanakupillai',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'A clearer view of every rupee.',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodyLarge
                                        ?.copyWith(
                                          color: AppColors.onGradientSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                        decoration: BoxDecoration(
                          color: context.appColors.card,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(30),
                          ),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: _LoginForm(
                              isAuthorization: isAuthorization,
                              failure: failure,
                              diagnostic: diagnostic,
                              state: state,
                              controller: controller,
                            ),
                          ),
                        ),
                      ),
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
}

class _LoginForm extends StatelessWidget {
  const _LoginForm({
    required this.isAuthorization,
    required this.failure,
    required this.diagnostic,
    required this.state,
    required this.controller,
  });

  final bool isAuthorization;
  final AuthFailure? failure;
  final AuthDiagnosticSnapshot? diagnostic;
  final AuthState state;
  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    final AppThemeColors colors = context.appColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          isAuthorization ? 'Connect your Google Drive' : 'Welcome',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          isAuthorization
              ? 'Allow access to files you choose to create or open in this app.'
              : 'Sign in to keep your journal in your Google Sheet.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 20),
        if (failure != null) ...<Widget>[
          Builder(
            builder: (BuildContext context) {
              final AppUserError userError = AppErrorHandler.from(failure!);
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.errorSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.error.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      userError.title,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      userError.message,
                      style: TextStyle(color: colors.error),
                    ),
                    if (diagnostic != null &&
                        diagnostic!.stage != 'idle') ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        'Stage: ${diagnostic!.stage} · Init: ${diagnostic!.initializationCompleted ? 'Yes' : 'No'} · Code: ${diagnostic!.googleSignInErrorCode} · Account: ${diagnostic!.accountReturned == true ? 'Yes' : 'No'} · ID token: ${diagnostic!.idTokenReceived == true ? 'Yes' : 'No'}',
                        key: const Key('login-auth-diagnostic-line'),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colors.error),
                      ),
                      if (diagnostic!.exceptionDescription.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          'Detail: ${diagnostic!.exceptionDescription}',
                          key: const Key('login-auth-diagnostic-detail'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.error),
                        ),
                      ],
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton(
            onPressed: state.isBusy
                ? null
                : () => isAuthorization
                      ? controller.authorizeAndContinue()
                      : controller.signIn(),
            style: OutlinedButton.styleFrom(
              backgroundColor: isDark ? const Color(0xFF131314) : Colors.white,
              foregroundColor: isDark
                  ? const Color(0xFFE3E3E3)
                  : const Color(0xFF1F1F1F),
              side: BorderSide(
                color: isDark
                    ? const Color(0xFF8E918F)
                    : const Color(0xFF747775),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            child: state.isBusy
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          state is AuthBusy
                              ? (state as AuthBusy).step
                              : 'Please wait…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  )
                : const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        GoogleMark(size: 20),
                        SizedBox(width: 12),
                        Text(
                          'Continue with Google',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        if (isAuthorization && !state.isBusy) ...<Widget>[
          const SizedBox(height: 8),
          TextButton(
            onPressed: controller.signOut,
            child: const Text('Use a different Google account'),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Your spreadsheet stays in your Google Drive. We only request access when needed.',
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.labels, fontSize: 12),
        ),
      ],
    );
  }
}

class ConnectedScreen extends ConsumerWidget {
  const ConnectedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthState state = ref.watch(authControllerProvider);
    if (state is! AuthSignedIn) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final GoogleSignInAccount user = state.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Google connected')),
      body: ResponsiveListView(
        children: <Widget>[
          SurfaceCard(
            child: Column(
              children: <Widget>[
                CircleAvatar(
                  radius: 38,
                  backgroundImage: user.photoUrl == null
                      ? null
                      : NetworkImage(user.photoUrl!),
                  child: user.photoUrl == null
                      ? const Icon(Icons.person_rounded, size: 36)
                      : null,
                ),
                const SizedBox(height: 14),
                Text(
                  user.displayName ?? 'Google account',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(user.email, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader(title: 'Access granted'),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final String scope in state.grantedScopes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.income,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SelectableText(
                            scope,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 24),
                const Text(
                  'Drive token check',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  'Connected · ${state.tokenTestResult}',
                  style: const TextStyle(color: AppColors.income),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(authControllerProvider.notifier).disconnect();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(Icons.link_off_rounded),
            label: const Text('Disconnect Google account'),
          ),
          const SizedBox(height: 10),
          const Text(
            'Sign out ends this app session. Disconnect also revokes this app’s Google authorization.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.labels, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

enum ReconnectReason {
  offline,
  sessionExpired,
  revokedPermission,
  trashedOrDeletedFile,
  quotaExceeded,
  schemaMismatch,
  differentAccount;

  static ReconnectReason? fromQuery(String? raw) => switch (raw) {
    'offline' || 'network' => ReconnectReason.offline,
    'session' ||
    'expired' ||
    'session_expired' => ReconnectReason.sessionExpired,
    'revoked' || 'permission' => ReconnectReason.revokedPermission,
    'missing' || 'trashed' => ReconnectReason.trashedOrDeletedFile,
    'quota' || 'rate_limit' => ReconnectReason.quotaExceeded,
    'schema' || 'schema_mismatch' => ReconnectReason.schemaMismatch,
    'account' || 'different_account' => ReconnectReason.differentAccount,
    _ => null,
  };
}

class ReconnectScreen extends ConsumerStatefulWidget {
  const ReconnectScreen({this.initialReason, super.key});

  final ReconnectReason? initialReason;

  @override
  ConsumerState<ReconnectScreen> createState() => _ReconnectScreenState();
}

class _ReconnectScreenState extends ConsumerState<ReconnectScreen> {
  late ReconnectReason _reason;
  bool _actionBusy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _reason = widget.initialReason ?? ReconnectReason.revokedPermission;
  }

  Future<void> _retrySyncAndReturn() async {
    setState(() {
      _actionBusy = true;
      _statusMessage = null;
    });
    try {
      await ref.read(expenseDataProvider.notifier).refresh(force: true);
      final data = ref.read(expenseDataProvider);
      if (!mounted) return;
      if (data.error == null) {
        if (GoRouter.maybeOf(context) != null) {
          context.go('/home');
        }
      } else {
        setState(() => _statusMessage = data.error);
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _repairSchema() async {
    final String? id = ref.read(expenseDataProvider).spreadsheetId;
    if (id == null || id.isEmpty) {
      if (GoRouter.maybeOf(context) != null) {
        context.go('/connect-spreadsheet');
      }
      return;
    }
    setState(() {
      _actionBusy = true;
      _statusMessage = null;
    });
    try {
      final repo = ref.read(spreadsheetConnectionRepositoryProvider);
      final inspection = await repo.inspectExistingSpreadsheetInput(id);
      if (inspection.inspection != null && inspection.inspection!.canRepair) {
        await repo.repairWorkbookWithConsent(id, inspection.inspection!);
      }
      await ref.read(expenseDataProvider.notifier).refresh(force: true);
      if (!mounted) return;
      if (ref.read(expenseDataProvider).error == null &&
          GoRouter.maybeOf(context) != null) {
        context.go('/home');
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _statusMessage = 'Could not repair automatically. Connect another spreadsheet or retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthState state = ref.watch(authControllerProvider);
    final data = ref.watch(expenseDataProvider);
    final bool busy = state.isBusy || _actionBusy;

    final (
      IconData heroIcon,
      String headline,
      String detail,
      String primaryLabel,
    ) = switch (_reason) {
      ReconnectReason.offline => (
        Icons.wifi_off_rounded,
        'You are offline',
        'No internet connection detected. Cached data remains readable and will sync automatically when you reconnect.',
        'Retry connection',
      ),
      ReconnectReason.sessionExpired => (
        Icons.schedule_rounded,
        'Your Google session expired',
        state is AuthReconnectRequired
            ? AppErrorHandler.from(state.failure).message
            : 'Your session has expired. Please sign in again to continue.',
        'Reconnect Google',
      ),
      ReconnectReason.revokedPermission => (
        Icons.lock_reset_rounded,
        'Restore Google Drive access',
        state is AuthReconnectRequired
            ? AppErrorHandler.from(state.failure).message
            : 'Google Drive permission was revoked or expired. Re-authorize Drive access to resume syncing without losing your workbook.',
        'Re-authorize Google Drive',
      ),
      ReconnectReason.trashedOrDeletedFile => (
        Icons.delete_sweep_outlined,
        'Workbook missing or in Trash',
        'Your linked spreadsheet (${data.spreadsheetName ?? 'Expense_Tracker_Data'}) could not be accessed because it was deleted, trashed in Google Drive, or unshared. Your Google account stays signed in.',
        'Choose or create another spreadsheet',
      ),
      ReconnectReason.quotaExceeded => (
        Icons.hourglass_top_rounded,
        'Google quota reached',
        'Google Drive or Sheets temporarily rate-limited requests (or Drive storage is full). Wait a moment and retry.',
        'Retry later',
      ),
      ReconnectReason.schemaMismatch => (
        Icons.build_circle_outlined,
        'Schema mismatch detected',
        'Your spreadsheet is missing required tabs or column headers (Transactions, Categories, Settings, Budgets). Repair adds only missing tabs/headers and keeps your existing data.',
        'Repair spreadsheet',
      ),
      ReconnectReason.differentAccount => (
        Icons.switch_account_outlined,
        'Switch Google account',
        'Currently signed in as ${state.account?.email ?? data.accountEmail ?? 'Google account'}. Switch accounts if your spreadsheet belongs to another Google Drive.',
        'Switch Google account',
      ),
    };

    return Scaffold(
      backgroundColor: context.appColors.pageBackground,
      appBar: AppBar(title: const Text('Connection recovery')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SurfaceCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: AppColors.orangePillSurface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          heroIcon,
                          size: 24,
                          color: AppColors.brandStart,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      headline,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      detail,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    if (_reason == ReconnectReason.offline) ...<Widget>[
                      const SizedBox(height: 12),
                      const Center(child: ConnectionStatusBadge()),
                    ],
                    if (_statusMessage != null) ...<Widget>[
                      const SizedBox(height: 10),
                      Text(
                        AppErrorHandler.looksTechnical(_statusMessage!)
                            ? AppErrorHandler.from(_statusMessage!).message
                            : _statusMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.brandStart,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        ChoiceChip(
                          key: const Key('reconnect-tab-revoked'),
                          label: const Text('Permission revoked'),
                          selected:
                              _reason == ReconnectReason.revokedPermission,
                          onSelected: (_) => setState(
                            () => _reason = ReconnectReason.revokedPermission,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-missing'),
                          label: const Text('Missing / trashed'),
                          selected:
                              _reason == ReconnectReason.trashedOrDeletedFile,
                          onSelected: (_) => setState(
                            () =>
                                _reason = ReconnectReason.trashedOrDeletedFile,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-account'),
                          label: const Text('Different account'),
                          selected: _reason == ReconnectReason.differentAccount,
                          onSelected: (_) => setState(
                            () => _reason = ReconnectReason.differentAccount,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-offline'),
                          label: const Text('Offline'),
                          selected: _reason == ReconnectReason.offline,
                          onSelected: (_) =>
                              setState(() => _reason = ReconnectReason.offline),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-session'),
                          label: const Text('Session expired'),
                          selected: _reason == ReconnectReason.sessionExpired,
                          onSelected: (_) => setState(
                            () => _reason = ReconnectReason.sessionExpired,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-quota'),
                          label: const Text('Quota limit'),
                          selected: _reason == ReconnectReason.quotaExceeded,
                          onSelected: (_) => setState(
                            () => _reason = ReconnectReason.quotaExceeded,
                          ),
                        ),
                        ChoiceChip(
                          key: const Key('reconnect-tab-schema'),
                          label: const Text('Schema mismatch'),
                          selected: _reason == ReconnectReason.schemaMismatch,
                          onSelected: (_) => setState(
                            () => _reason = ReconnectReason.schemaMismatch,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('reconnect-primary-btn'),
                      onPressed: busy
                          ? null
                          : () async {
                              switch (_reason) {
                                case ReconnectReason.offline:
                                case ReconnectReason.quotaExceeded:
                                  await _retrySyncAndReturn();
                                case ReconnectReason.schemaMismatch:
                                  await _repairSchema();
                                case ReconnectReason.sessionExpired:
                                case ReconnectReason.revokedPermission:
                                  await ref
                                      .read(authControllerProvider.notifier)
                                      .reconnect();
                                  if (context.mounted &&
                                      ref.read(authControllerProvider)
                                          is AuthSignedIn &&
                                      GoRouter.maybeOf(context) != null) {
                                    context.go('/home');
                                  }
                                case ReconnectReason.trashedOrDeletedFile:
                                  if (context.mounted &&
                                      GoRouter.maybeOf(context) != null) {
                                    context.go('/select-spreadsheet');
                                  }
                                case ReconnectReason.differentAccount:
                                  await ref
                                      .read(authControllerProvider.notifier)
                                      .signOut();
                                  if (context.mounted &&
                                      GoRouter.maybeOf(context) != null) {
                                    context.go('/login');
                                  }
                              }
                            },
                      child: busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(primaryLabel),
                    ),
                    if (_reason == ReconnectReason.trashedOrDeletedFile ||
                        _reason == ReconnectReason.schemaMismatch) ...<Widget>[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        key: const Key('reconnect-paste-url-btn'),
                        onPressed: () {
                          if (GoRouter.maybeOf(context) != null) {
                            context.go('/connect-spreadsheet');
                          }
                        },
                        child: const Text('Connect existing spreadsheet URL'),
                      ),
                    ],
                    if (_reason == ReconnectReason.revokedPermission ||
                        _reason == ReconnectReason.sessionExpired) ...<Widget>[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () =>
                            ref.read(authControllerProvider.notifier).signOut(),
                        child: const Text('Sign out'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WalletMark extends StatelessWidget {
  const WalletMark({super.key, this.size = 64});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.24),
    child: Image.asset(
      'assets/logo/AppLogo.png',
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder:
          (BuildContext context, Object error, StackTrace? stackTrace) =>
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(size * 0.28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.26),
                  ),
                ),
                child: Icon(
                  Icons.account_balance_wallet_rounded,
                  color: Colors.white,
                  size: size * 0.54,
                ),
              ),
    ),
  );
}

class GoogleMark extends StatelessWidget {
  const GoogleMark({this.size = 20, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: const CustomPaint(painter: _GoogleMarkPainter()),
  );
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double sx = size.width / 24.0;
    final double sy = size.height / 24.0;
    canvas.save();
    canvas.scale(sx, sy);

    // Official Google 'G' identity mark (4 brand colors on 24x24 viewBox).
    final Path bluePath = Path()
      ..moveTo(22.56, 12.25)
      ..cubicTo(22.56, 11.47, 22.49, 10.72, 22.36, 10.0)
      ..lineTo(12.0, 10.0)
      ..lineTo(12.0, 14.26)
      ..lineTo(17.92, 14.26)
      ..cubicTo(17.66, 15.63, 16.88, 16.79, 15.71, 17.57)
      ..lineTo(15.71, 20.34)
      ..lineTo(19.28, 20.34)
      ..cubicTo(21.36, 18.42, 22.56, 15.6, 22.56, 12.25)
      ..close();
    canvas.drawPath(bluePath, Paint()..color = const Color(0xFF4285F4));

    final Path greenPath = Path()
      ..moveTo(12.0, 23.0)
      ..cubicTo(14.97, 23.0, 17.46, 22.02, 19.28, 20.34)
      ..lineTo(15.71, 17.57)
      ..cubicTo(14.73, 18.23, 13.48, 18.63, 12.0, 18.63)
      ..cubicTo(9.14, 18.63, 6.71, 16.7, 5.84, 14.1)
      ..lineTo(2.18, 14.1)
      ..lineTo(2.18, 16.94)
      ..cubicTo(3.99, 20.53, 7.7, 23.0, 12.0, 23.0)
      ..close();
    canvas.drawPath(greenPath, Paint()..color = const Color(0xFF34A853));

    final Path yellowPath = Path()
      ..moveTo(5.84, 14.09)
      ..cubicTo(5.62, 13.43, 5.49, 12.73, 5.49, 12.0)
      ..cubicTo(5.49, 11.27, 5.62, 10.57, 5.84, 9.91)
      ..lineTo(5.84, 7.07)
      ..lineTo(2.18, 7.07)
      ..cubicTo(1.43, 8.55, 1.0, 10.22, 1.0, 12.0)
      ..cubicTo(1.0, 13.78, 1.43, 15.45, 2.18, 16.93)
      ..lineTo(5.03, 14.71)
      ..lineTo(5.84, 14.09)
      ..close();
    canvas.drawPath(yellowPath, Paint()..color = const Color(0xFFFBBC05));

    final Path redPath = Path()
      ..moveTo(12.0, 5.38)
      ..cubicTo(13.62, 5.38, 15.06, 5.94, 16.21, 7.02)
      ..lineTo(19.36, 3.87)
      ..cubicTo(17.45, 2.09, 14.97, 1.0, 12.0, 1.0)
      ..cubicTo(7.7, 1.0, 3.99, 3.47, 2.18, 7.07)
      ..lineTo(5.84, 9.91)
      ..cubicTo(6.71, 7.31, 9.14, 5.38, 12.0, 5.38)
      ..close();
    canvas.drawPath(redPath, Paint()..color = const Color(0xFFEA4335));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
