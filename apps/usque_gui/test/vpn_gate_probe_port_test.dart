import 'package:flutter_test/flutter_test.dart';
import 'package:usque/models/vpngate_models.dart';
import 'package:usque/services/control_codec.dart';

void main() {
  test('probe port preserves only valid integers and accepts old engines', () {
    expect(VpnGateServer.fromMap({}).probePort, isNull);
    for (final value in [null, 0, -1, 65536, 1194.0, '1194']) {
      expect(VpnGateServer.fromMap({'probe_port': value}).probePort, isNull);
    }
    for (final value in [1, 1194, 65535]) {
      expect(VpnGateServer.fromMap({'probe_port': value}).probePort, value);
    }
    expect(
      VpnGateServer.fromMap({'probe_port': 1194}),
      isNot(VpnGateServer.fromMap({'probe_port': 443})),
    );
  });

  test('protobuf field 15 carries a real port without borrowing ping', () {
    const codec = ControlCodec();
    final server = ControlPayloadWriter()
      ..string(1, 'fixture')
      ..string(2, 'fixture')
      ..string(3, '8.8.8.8')
      ..unsigned(7, 23)
      ..string(10, 'fixture-config')
      ..string(14, 'tcp')
      ..unsigned(15, 1917);
    final list = ControlPayloadWriter()..message(1, server.takeBytes());
    final response = ControlPayloadWriter()
      ..string(1, 'probe')
      ..message(23, list.takeBytes());
    final node = codec
        .decodeResponse(codec.frame(response.takeBytes()), 'probe')
        .vpnGateDirectory!
        .servers
        .single;
    expect(node.probePort, 1917);
    expect(node.pingMs, 23);
  });
}
