import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/protocol/inbound_message.dart';

class _Transport implements Transport {
  @override
  Future<void> connect({String? target}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Stream<bool>? connectionEvents() => null;
  @override
  Stream<Uint8List> rawPackets() => const Stream.empty();
  @override
  Future<void> sendFrame(String frameHex) async {}
}

String _reply(String field) => '8080F00000000100000000${field}000A0000F7';

class _Service extends DeviceService {
  _Service(this.field) : super(_Transport());
  final String field;
  final replies = StreamController<InboundMessage>.broadcast();
  @override
  Stream<InboundMessage> get inbound => replies.stream;
  @override
  Future<void> sendFrame(String frameHex) async {
    // A hardware selection can interrupt any requested dump. The read must
    // stay pending for its own reply, not decode this as preset parameter data.
    replies.add(
      DataFrame(_reply(field == '01020403' ? '01020401' : '01020403')),
    );
    replies.add(DataFrame(_reply(field)));
  }
}

void main() {
  for (final field in ['01020401', '01020100', '01020400', '01020403']) {
    test('read $field ignores interleaved replies for other fields', () async {
      final service = _Service(field);
      final read = switch (field) {
        '01020401' => service.requestStateDump(),
        '01020100' => service.requestGlobalSettings(),
        '01020400' => service.requestPresetNames(),
        _ => service.requestPresetIndex(),
      };
      expect(await read, _reply(field));
      await service.replies.close();
      service.dispose();
    });
  }
}
