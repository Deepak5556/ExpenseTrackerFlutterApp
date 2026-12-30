import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ConnectivityProbe = Future<bool> Function();

/// Lightweight zero-dependency connectivity monitor that polls DNS reachability
/// only while the app is offline and triggers [onReconnected] once online.
///
/// Justification for zero external packages: avoids adding platform plugins or
/// extra Android network-state permissions; actual reachability is verified via
/// lightweight `InternetAddress.lookup` with a strict timeout.
class ConnectivityMonitor {
  ConnectivityMonitor({
    ConnectivityProbe? probe,
    this.pollInterval = const Duration(seconds: 8),
  }) : _probe = probe ?? _defaultProbe;

  final ConnectivityProbe _probe;
  final Duration pollInterval;
  Timer? _timer;
  bool _checking = false;

  static Future<bool> _defaultProbe() async {
    if (Platform.environment['FLUTTER_TEST'] == 'true') {
      return true;
    }
    try {
      final List<InternetAddress> result = await InternetAddress.lookup(
        'clients3.google.com',
      ).timeout(const Duration(seconds: 4));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isOnline() => _probe();

  void watchUntilOnline({required void Function() onReconnected}) {
    if (_timer != null) return;
    _timer = Timer.periodic(pollInterval, (_) async {
      await checkOnce(onReconnected: onReconnected);
    });
  }

  Future<bool> checkOnce({required void Function() onReconnected}) async {
    if (_checking) return false;
    _checking = true;
    try {
      final bool online = await _probe();
      if (online) {
        stop();
        onReconnected();
      }
      return online;
    } finally {
      _checking = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => stop();
}

final Provider<ConnectivityMonitor> connectivityMonitorProvider =
    Provider<ConnectivityMonitor>((Ref ref) {
      final ConnectivityMonitor monitor = ConnectivityMonitor();
      ref.onDispose(monitor.dispose);
      return monitor;
    });
