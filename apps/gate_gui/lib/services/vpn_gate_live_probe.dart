import 'dart:async';
import 'dart:io';

import '../models/vpngate_models.dart';

/// A TCP handshake on this device's current route, not an OpenVPN tunnel test.
class VpnGateLiveResult {
  const VpnGateLiveResult({
    required this.reachable,
    required this.checkedAt,
    this.connectMs,
  });

  final bool reachable;
  final DateTime checkedAt;
  final int? connectMs;

  bool isFreshAt(DateTime now) {
    final age = now.difference(checkedAt);
    return !age.isNegative && age < const Duration(minutes: 1);
  }
}

class VpnGateLiveProbe {
  static const timeout = Duration(seconds: 3);
  final Set<ConnectionTask<Socket>> _pending = {};
  bool _cancelled = false;

  static bool supports(VpnGateServer server) =>
      server.protocol == 'tcp' &&
      InternetAddress.tryParse(server.ip) != null &&
      server.probePort != null &&
      server.probePort! > 0 &&
      server.probePort! <= 65535;

  Future<VpnGateLiveResult?> check(VpnGateServer server) async {
    if (_cancelled || !supports(server)) return null;
    ConnectionTask<Socket>? task;
    Socket? socket;
    var expired = false;
    final watch = Stopwatch()..start();
    try {
      // A literal address avoids DNS substituting a different probe target.
      final connecting = await Socket.startConnect(
        InternetAddress(server.ip),
        server.probePort!,
      );
      task = connecting;
      _pending.add(connecting);
      if (_cancelled) {
        connecting.cancel();
      }
      // Always observe the connection future, including cancellation errors.
      // A connection that wins a race with the timeout must still be closed.
      socket = await connecting.socket.then((connected) {
        if (_cancelled || expired) connected.destroy();
        return connected;
      }).timeout(timeout, onTimeout: () {
        expired = true;
        connecting.cancel();
        throw TimeoutException('VPN Gate TCP check timed out');
      });
      if (_cancelled) return null;
      return VpnGateLiveResult(
        reachable: true,
        checkedAt: DateTime.now(),
        connectMs: watch.elapsedMilliseconds,
      );
    } on Object {
      if (_cancelled) return null;
      return VpnGateLiveResult(reachable: false, checkedAt: DateTime.now());
    } finally {
      if (task != null) _pending.remove(task);
      socket?.destroy();
    }
  }

  void cancel() {
    _cancelled = true;
    for (final task in _pending) {
      task.cancel();
    }
    _pending.clear();
  }
}
