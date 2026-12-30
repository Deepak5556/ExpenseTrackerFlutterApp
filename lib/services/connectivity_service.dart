import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'connectivity_monitor.dart';

/// Immutable snapshot of verified device internet reachability.
@immutable
class ConnectivityState {
  const ConnectivityState({
    this.isOnline = true,
    this.isChecking = false,
    this.lastCheckedAt,
    this.lastOnlineAt,
  });

  final bool isOnline;
  final bool isChecking;
  final DateTime? lastCheckedAt;
  final DateTime? lastOnlineAt;

  ConnectivityState copyWith({
    bool? isOnline,
    bool? isChecking,
    DateTime? lastCheckedAt,
    DateTime? lastOnlineAt,
  }) {
    return ConnectivityState(
      isOnline: isOnline ?? this.isOnline,
      isChecking: isChecking ?? this.isChecking,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      lastOnlineAt: lastOnlineAt ?? this.lastOnlineAt,
    );
  }
}

/// Centralized connectivity coordinator backed by [ConnectivityMonitor] DNS
/// reachability checks. Avoids duplicate probes and suppresses alert churn.
class ConnectivityService extends Notifier<ConnectivityState> {
  Future<bool>? _inFlightCheck;

  ConnectivityMonitor get _monitor => ref.read(connectivityMonitorProvider);

  @override
  ConnectivityState build() => const ConnectivityState();

  /// Probes actual internet reachability once (deduplicating concurrent calls)
  /// and notifies listeners on transition without triggering unwanted navigation.
  Future<bool> checkNow({VoidCallback? onReconnected}) {
    final Future<bool>? active = _inFlightCheck;
    if (active != null) return active;

    final Future<bool> run = _performCheck(onReconnected: onReconnected);
    _inFlightCheck = run;
    return run.whenComplete(() {
      if (identical(_inFlightCheck, run)) {
        _inFlightCheck = null;
      }
    });
  }

  Future<bool> _performCheck({VoidCallback? onReconnected}) async {
    state = state.copyWith(isChecking: true);
    try {
      final bool online = await _monitor.isOnline();
      final DateTime now = DateTime.now();
      final bool wasOffline = !state.isOnline;
      state = state.copyWith(
        isOnline: online,
        isChecking: false,
        lastCheckedAt: now,
        lastOnlineAt: online ? now : state.lastOnlineAt,
      );
      if (online) {
        _monitor.stop();
        if (wasOffline) {
          onReconnected?.call();
        }
      }
      return online;
    } catch (_) {
      state = state.copyWith(
        isOnline: false,
        isChecking: false,
        lastCheckedAt: DateTime.now(),
      );
      return false;
    }
  }

  /// Marks the app offline after a verified transport/timeout error and starts
  /// lightweight background probing until connectivity returns.
  void reportOffline({VoidCallback? onReconnected}) {
    if (state.isOnline) {
      state = state.copyWith(isOnline: false, lastCheckedAt: DateTime.now());
    }
    _monitor.watchUntilOnline(
      onReconnected: () {
        final DateTime now = DateTime.now();
        state = state.copyWith(
          isOnline: true,
          isChecking: false,
          lastCheckedAt: now,
          lastOnlineAt: now,
        );
        onReconnected?.call();
      },
    );
  }

  /// Marks connectivity healthy after a successful network request.
  void reportOnline() {
    _monitor.stop();
    final DateTime now = DateTime.now();
    if (!state.isOnline || state.isChecking) {
      state = state.copyWith(
        isOnline: true,
        isChecking: false,
        lastCheckedAt: now,
        lastOnlineAt: now,
      );
    }
  }
}

final NotifierProvider<ConnectivityService, ConnectivityState>
connectivityServiceProvider =
    NotifierProvider<ConnectivityService, ConnectivityState>(
      ConnectivityService.new,
    );
