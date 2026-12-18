import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bridges unsaved-form confirmation from the `/add` shell tab to [AppShell]
/// without stacking two [PopScope] handlers on the same [ModalRoute].
class BackNavigationCoordinator {
  Future<bool> Function()? unsavedAddGuard;
  VoidCallback? resetUnsavedAddForm;
}

final Provider<BackNavigationCoordinator> backNavigationCoordinatorProvider =
    Provider<BackNavigationCoordinator>((Ref ref) => BackNavigationCoordinator());

/// Injectable exit handler so widget tests can verify double-back exit on Home
/// without terminating the Dart test process.
final Provider<Future<void> Function()> exitAppHandlerProvider =
    Provider<Future<void> Function()>(
      (Ref ref) => () => SystemNavigator.pop(),
    );
