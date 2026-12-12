import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/models/vpngate_models.dart';
import 'package:usque/services/vpn_gate_live_probe.dart';

VpnGateServer node(int? port, {String protocol = 'tcp', String ip = '127.0.0.1'}) =>
    VpnGateServer(
      id: 'fixture',
      ip: ip,
      hostname: 'fixture',
      configSha256: 'fixture-config',
      protocol: protocol,
      probePort: port,
    );

class LateSocket implements Socket {
  bool destroyed = false;

  @override
  void destroy() => destroyed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('uses the published TCP port and records a real handshake', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = listener.listen((socket) => socket.destroy());
    final probe = VpnGateLiveProbe();
    try {
      final before = DateTime.now();
      final result = await probe.check(node(listener.port));
      expect(result, isNotNull);
      expect(result!.reachable, isTrue);
      expect(result.connectMs, greaterThanOrEqualTo(0));
      expect(result.checkedAt.isBefore(before), isFalse);
    } finally {
      probe.cancel();
      await subscription.cancel();
      await listener.close();
    }
  });

  test('connection refusal reports failure without a fabricated latency', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = listener.port;
    await listener.close();
    final result = await VpnGateLiveProbe().check(node(port));
    expect(result, isNotNull);
    expect(result!.reachable, isFalse);
    expect(result.connectMs, isNull);
  });

  test('UDP, missing ports and nonliteral targets are not TCP-tested', () async {
    final probe = VpnGateLiveProbe();
    for (final server in [
      node(null),
      node(0),
      node(65536),
      node(443, protocol: 'udp'),
      node(443, ip: 'fixture.invalid'),
    ]) {
      expect(VpnGateLiveProbe.supports(server), isFalse);
      expect(await probe.check(server), isNull);
    }
  });

  test('cancelling a pending check discards its result', () async {
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = listener.listen((socket) => socket.destroy());
    final probe = VpnGateLiveProbe();
    try {
      final pending = probe.check(node(listener.port));
      probe.cancel();
      expect(await pending, isNull);
      expect(await probe.check(node(listener.port)), isNull);
    } finally {
      await subscription.cancel();
      await listener.close();
    }
  });

  test('local results expire at one minute and never accept future times', () {
    final now = DateTime.utc(2026, 12, 12, 6);
    final result = VpnGateLiveResult(reachable: true, checkedAt: now);
    expect(result.isFreshAt(now), isTrue);
    expect(result.isFreshAt(now.add(const Duration(seconds: 59))), isTrue);
    expect(result.isFreshAt(now.add(const Duration(minutes: 1))), isFalse);
    expect(result.isFreshAt(now.subtract(const Duration(seconds: 1))), isFalse);
  });

  test('timeout cancels the attempt and closes a socket that arrives late', () async {
    final completed = Completer<Socket>();
    final lateSocket = LateSocket();
    var cancelled = false;
    final result = await IOOverrides.runZoned(
      () => VpnGateLiveProbe().check(node(1194)),
      socketStartConnect: (host, port, {sourceAddress, int sourcePort = 0}) async =>
          ConnectionTask.fromSocket(completed.future, () => cancelled = true),
    );
    expect(result!.reachable, isFalse);
    expect(result.connectMs, isNull);
    expect(cancelled, isTrue);
    completed.complete(lateSocket);
    await Future<void>.delayed(Duration.zero);
    expect(lateSocket.destroyed, isTrue);
  });

  test('cancel observes the socket error instead of leaking an async error', () async {
    final completed = Completer<Socket>();
    final taskReady = Completer<void>();
    final probe = VpnGateLiveProbe();
    final result = IOOverrides.runZoned(
      () => probe.check(node(1194)),
      socketStartConnect: (host, port, {sourceAddress, int sourcePort = 0}) async {
        taskReady.complete();
        return ConnectionTask.fromSocket(completed.future, () {
          completed.completeError(const SocketException('fixture cancelled'));
        });
      },
    );
    await taskReady.future;
    await Future<void>.delayed(Duration.zero);
    probe.cancel();
    expect(await result, isNull);
  });
}
