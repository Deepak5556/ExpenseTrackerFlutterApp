import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_design_tokens.dart';

/// User decision returned from the centralized [showUnsavedChangesDialog].
enum UnsavedChangesDecision {
  /// Validate and save pending changes, then proceed with navigation.
  saveChanges,

  /// Discard unsaved form modifications and proceed with navigation.
  discardChanges,

  /// Abort navigation and keep the user on the current form.
  stayHere,
}

/// Centralized, reusable guard against losing unsaved form edits across
/// Android system back, bottom navigation switches, close buttons, and route pops.
abstract final class UnsavedChangesGuard {
  static bool _dialogOpen = false;

  /// Shows the standardized three-option confirmation dialog when a screen
  /// contains unsaved edits.
  static Future<UnsavedChangesDecision> showDialogPrompt(
    BuildContext context,
  ) async {
    if (_dialogOpen) {
      return UnsavedChangesDecision.stayHere;
    }
    _dialogOpen = true;
    try {
      final UnsavedChangesDecision? decision =
          await showDialog<UnsavedChangesDecision>(
            context: context,
            barrierDismissible: false,
            builder: (BuildContext dialogContext) {
              return AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.card),
                ),
                title: const Text(
                  'Unsaved Changes',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                content: const Text(
                  'You have unsaved changes. What would you like to do?',
                ),
                actionsPadding: const EdgeInsets.fromLTRB(
                  AppSpacing.x4,
                  0,
                  AppSpacing.x4,
                  AppSpacing.x4,
                ),
                actions: <Widget>[
                  SizedBox(
                    width: double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FilledButton(
                          key: const Key('unsaved-save-changes-btn'),
                          onPressed: () =>
                              Navigator.of(dialogContext)
                                  .pop(UnsavedChangesDecision.saveChanges),
                          child: const Text('Save Changes'),
                        ),
                        const SizedBox(height: AppSpacing.x2),
                        OutlinedButton(
                          key: const Key('unsaved-discard-changes-btn'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: context.appColors.error,
                            side: BorderSide(color: context.appColors.error),
                          ),
                          onPressed: () =>
                              Navigator.of(dialogContext)
                                  .pop(UnsavedChangesDecision.discardChanges),
                          child: const Text('Discard Changes'),
                        ),
                        const SizedBox(height: AppSpacing.x1),
                        TextButton(
                          key: const Key('unsaved-stay-here-btn'),
                          onPressed: () =>
                              Navigator.of(dialogContext)
                                  .pop(UnsavedChangesDecision.stayHere),
                          child: const Text('Stay Here'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
      return decision ?? UnsavedChangesDecision.stayHere;
    } finally {
      _dialogOpen = false;
    }
  }

  /// Resolves whether a route or tab switch may leave the current form.
  ///
  /// - When [isDirty] is `false`, returns `true` immediately without prompting.
  /// - When `Save Changes` is chosen, awaits [onSave]; navigation is allowed
  ///   only if [onSave] succeeds (`true`).
  /// - When `Discard Changes` is chosen, runs [onDiscard] and returns `true`.
  /// - When `Stay Here` is chosen, keeps form edits untouched and returns `false`.
  static Future<bool> confirmNavigation(
    BuildContext context, {
    required bool isDirty,
    required Future<bool> Function() onSave,
    VoidCallback? onDiscard,
  }) async {
    if (!isDirty) return true;
    final UnsavedChangesDecision decision = await showDialogPrompt(context);
    switch (decision) {
      case UnsavedChangesDecision.saveChanges:
        return await onSave();
      case UnsavedChangesDecision.discardChanges:
        onDiscard?.call();
        return true;
      case UnsavedChangesDecision.stayHere:
        return false;
    }
  }
}

/// Drop-in [PopScope] wrapper for secondary form screens that share the
/// standardized "Unsaved Changes" Save / Discard / Stay confirmation flow.
class UnsavedChangesScope extends StatefulWidget {
  const UnsavedChangesScope({
    required this.isDirty,
    required this.onSave,
    required this.child,
    this.onDiscard,
    this.onLeaveConfirmed,
    this.enabled = true,
    super.key,
  });

  final bool isDirty;
  final Future<bool> Function() onSave;
  final VoidCallback? onDiscard;
  final VoidCallback? onLeaveConfirmed;
  final bool enabled;
  final Widget child;

  @override
  State<UnsavedChangesScope> createState() => _UnsavedChangesScopeState();
}

class _UnsavedChangesScopeState extends State<UnsavedChangesScope> {
  bool _resolving = false;

  Future<void> _handleBlockedPop() async {
    if (_resolving || !mounted) return;
    _resolving = true;
    try {
      final bool allowLeave = await UnsavedChangesGuard.confirmNavigation(
        context,
        isDirty: widget.isDirty,
        onSave: widget.onSave,
        onDiscard: widget.onDiscard,
      );
      if (!allowLeave || !mounted) return;
      if (widget.onLeaveConfirmed != null) {
        widget.onLeaveConfirmed!();
        return;
      }
      final GoRouter? router = GoRouter.maybeOf(context);
      if (router != null && router.canPop()) {
        router.pop();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else if (router != null) {
        router.go('/home');
      }
    } finally {
      _resolving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool shouldIntercept = widget.enabled && widget.isDirty;
    return PopScope(
      canPop: !shouldIntercept,
      onPopInvokedWithResult: (bool didPop, dynamic _) {
        if (didPop || !shouldIntercept) return;
        unawaited(_handleBlockedPop());
      },
      child: widget.child,
    );
  }
}
