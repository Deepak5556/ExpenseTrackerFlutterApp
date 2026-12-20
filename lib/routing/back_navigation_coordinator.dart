import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bridges unsaved-form confirmation from active shell tabs (such as `/add`)
/// to [AppShell] for both system back and bottom-navigation/rail tab switches
/// without stacking multiple [PopScope] handlers.
class BackNavigationCoordinator {
  Future<bool> Function()? unsavedAddGuard;
  VoidCallback? resetUnsavedAddForm;
}

final Provider<BackNavigationCoordinator> backNavigationCoordinatorProvider =
    Provider<BackNavigationCoordinator>(
      (Ref ref) => BackNavigationCoordinator(),
    );

/// Injectable exit handler so widget tests can verify double-back exit on Home
/// without terminating the Dart test process.
final Provider<Future<void> Function()> exitAppHandlerProvider =
    Provider<Future<void> Function()>(
      (Ref ref) =>
          () => SystemNavigator.pop(),
    );
