import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/protocol/cfw_asset_frames.dart';
import 'package:sonicmaster/protocol/clo_codec.dart';
import 'package:sonicmaster/protocol/sysex_chunk_upload.dart';

const _readTimeout = Duration(milliseconds: 30);
const _longName = '012345678901234567890123456789';

class _Pedal implements Transport {
  final inbound = StreamController<Uint8List>.broadcast();
  final slots = <int, String>{1: 'Clean', 10: _longName};
  final writes = <List<int>>[];
  final pending = <int>[];
  String firmwareTag = 'CFW 1.1.5';
  bool ignoreLongReads = false;
  bool commitWrite = true;
  bool refuse = false;
  bool omitFinalAck = false;
  void Function()? onChunk;

  @override
  Future<void> connect({String? target}) async {}

  @override
  Future<void> disconnect() async {}

  @override
  Stream<bool>? connectionEvents() => null;

  @override
  Stream<Uint8List> rawPackets() => inbound.stream;

  void reply(List<int> data) {
    for (final frame in SysexChunkUpload.buildChunks(
      Uint8List.fromList(data),
    )) {
      inbound.add(
        Uint8List.fromList([
          for (var i = 4; i < frame.length; i += 2)
            int.parse(frame.substring(i, i + 2), radix: 16),
        ]),
      );
    }
  }

  @override
  Future<void> sendFrame(String hex) async {
    final data = CfwAssetFrames.payload(hex)!;
    if (data[0] == 0x12) {
      final command = data[1];
      if (command == 0x2a) {
        reply([0x12, 0x2a, 2, ...List.filled(22, 0)]);
        final version = firmwareTag.codeUnits;
        reply([
          0x12,
          0x2a,
          1,
          ...version,
          ...List.filled(16 - version.length, 0),
          0,
          0,
          0,
          0,
          0,
          1,
          0,
          0,
        ]);
        return;
      }
      if (command == 0x20 || command == 0x24) {
        reply([0x12, command, ...List.filled(85, 0)]);
        return;
      }
      // Unsolicited traffic and the wrong bank must be ignored.
      reply([0x12, 0x1b, 3]);
      reply([0x12, command == 0x28 ? 0x29 : 0x28, 1, 1, ...List.filled(32, 0)]);
      if (ignoreLongReads) return;
      reply([
        0x12,
        command,
        1,
        10,
        for (var i = 1; i <= 10; i++) ...[
          if (slots[i] case final name?) ...[
            1,
            ...name.codeUnits,
            ...List.filled(31 - name.length, 0),
          ] else
            ...List.filled(32, 0),
        ],
      ]);
      return;
    }

    final total = int.parse(hex[11] + hex[13], radix: 16);
    final sequence = int.parse(hex[15] + hex[17], radix: 16);
    pending.addAll(data);
    final last = sequence + 1 == total;
    if (last) {
      final blob = List<int>.of(pending);
      pending.clear();
      writes.add(blob);
      final upload = blob[1] == 0x21 || blob[1] == 0x25;
      final nameOffset = upload ? 10 : 6;
      if (commitWrite && !refuse) {
        slots[blob[upload ? 6 : 2] + 1] = String.fromCharCodes(
          blob.skip(nameOffset).takeWhile((byte) => byte != 0),
        );
        reply([0x12, 0x1b, blob[nameOffset - 1] == 0x0a ? 4 : 3]);
      }
    }
    if (!last || !omitFinalAck) reply([0x14, 0x08, refuse ? 2 : 0]);
    onChunk?.call();
  }
}

void main() {
  test('CFW request and rename match independently generated frames', () {
    expect(
      CfwAssetFrames.namesRequest(.ir),
      '8080F0010100010000000201020208F7',
    );
    expect(
      CfwAssetFrames.namesRequest(.clone),
      '8080F0010600010000000201020209F7',
    );
    expect(CfwAssetFrames.rename(.ir, 10, _longName), [
      '8080F00B0D00020000010301010208000900000100000A0300030103020303030403050306030703080309030003010302F7',
      '8080F00E030002000101030303030403050306030703080309030003010302030303040305030603070308030900000000F7',
    ]);
    expect(() => CfwAssetFrames.rename(.clone, 11, 'Test'), throwsRangeError);
  });

  test(
    'CLO full file trims to pedal size, with checksum and header retained',
    () {
      const profile = CloProfile(
        biquad: [1, 0, 0, 0, 0],
        gains: [1, 1, 1, 1],
        arrayA: [1, .5],
        arrayB: [.5, .25],
      );
      final file = CloCodec.encode(profile);
      final pedalFile = CfwAssetFrames.clonePayload(file);
      expect(pedalFile, CloCodec.encode(profile, arrayBTaps: 512));
      expect(CfwAssetFrames.clonePayload(pedalFile), pedalFile);
      file[100] ^= 1;
      expect(() => CfwAssetFrames.clonePayload(file), throwsFormatException);
    },
  );

  test(
    'Clone trim scales both output poles only and preserves the original',
    () {
      const profile = CloProfile(
        biquad: [1, 0, 0, 0, 0],
        gains: [1, 2, 3, 4],
        arrayA: [1, .5],
        arrayB: [.5, .25],
      );
      final original = CloCodec.encode(profile);
      final pedal = CfwAssetFrames.clonePayload(original);
      final trimmed = CfwAssetFrames.clonePayload(original, trimDb: -8);
      expect(trimmed, CfwAssetFrames.clonePayload(pedal, trimDb: -8));
      expect(CfwAssetFrames.clonePayload(trimmed), trimmed);
      expect(original, CloCodec.encode(profile));

      final data = ByteData.sublistView(trimmed);
      expect(data.getFloat32(104, Endian.little), closeTo(.398107, .000001));
      expect(data.getFloat32(108, Endian.little), closeTo(.796214, .000001));
      expect(trimmed.sublist(112), pedal.sublist(112));
      for (final invalid in [double.nan, double.infinity, -13.0, .1]) {
        expect(
          () => CfwAssetFrames.clonePayload(pedal, trimDb: invalid),
          throwsFormatException,
        );
      }
    },
  );

  late _Pedal pedal;
  late DeviceService service;

  setUp(() {
    pedal = _Pedal();
    service = DeviceService(pedal)..startListening();
  });

  tearDown(() async {
    await service.dispose();
    await pedal.inbound.close();
  });

  Future<List<CfwAssetSlot>> write({
    CfwAssetBank bank = .ir,
    required CfwAssetSlot expected,
    required String name,
    Uint8List? audio,
  }) => service.writeCfwAsset(
    bank: bank,
    expected: expected,
    name: name,
    audio: audio,
    readTimeout: _readTimeout,
    ackTimeout: _readTimeout,
    uploadCommitTimeout: Duration.zero,
    renameCommitTimeout: Duration.zero,
  );

  test('firmware probe accepts the complete Pocket Master About tag', () async {
    pedal.firmwareTag = 'V1.3.3-CFW1.1.5';
    expect(await service.requestCfwVersion(timeout: _readTimeout), '1.1.5');
    expect(pedal.writes, isEmpty);
  });

  test('firmware probe reads the v1 report from reassembled frames', () async {
    expect(await service.requestCfwVersion(timeout: _readTimeout), '1.1.5');
    expect(pedal.writes, isEmpty);
  });

  test(
    'read requires ten slots and matches bank across fragmented replies',
    () async {
      final names = await service.readCfwAssetSlots(.ir, timeout: _readTimeout);
      expect(names.length, 10);
      expect(names[1], (slot: 2, occupied: false, name: ''));
      expect(names.last, (slot: 10, occupied: true, name: _longName));
      expect(pedal.writes, isEmpty);
    },
  );

  test('rename reads back even if the final ACK was lost', () async {
    pedal.omitFinalAck = true;
    final result = await write(
      bank: .clone,
      expected: (slot: 10, occupied: true, name: _longName),
      name: 'Stage profile',
    );
    expect(result.last.name, 'Stage profile');
    expect(pedal.writes.single.take(6), [0x11, 0x26, 9, 0, 0, 0x0f]);
  });

  for (final bank in CfwAssetBank.values) {
    test(
      '${bank.name} same-name upload to slot 10 verifies staging and final name',
      () async {
        final audio = Uint8List(bank.payloadLength)..[0] = 0x2a;
        final result = await write(
          bank: bank,
          expected: (slot: 10, occupied: true, name: _longName),
          name: _longName,
          audio: audio,
        );
        final [upload, rename] = pedal.writes;
        expect(upload.take(10), [
          0x11,
          bank.uploadCommand,
          0,
          0,
          0,
          0,
          9,
          0,
          bank == .ir ? 0x10 : 0,
          bank == .ir ? 0x0a : 0x0f,
        ]);
        expect(upload.sublist(74), audio);
        expect(rename[1], bank.longCommand);
        expect(result.last.name, _longName);
      },
    );
  }

  test('stale destination and missing capabilities send no writes', () async {
    const expected = (slot: 2, occupied: false, name: '');
    pedal.slots[2] = 'Changed';
    await expectLater(write(expected: expected, name: 'New'), throwsStateError);
    pedal.ignoreLongReads = true;
    await expectLater(write(expected: expected, name: 'New'), throwsStateError);
    expect(pedal.writes, isEmpty);
  });

  test(
    'ACK without changed name does not succeed or send staged rename',
    () async {
      pedal.commitWrite = false;
      await expectLater(
        write(
          expected: (slot: 10, occupied: true, name: _longName),
          name: _longName,
          audio: Uint8List(CfwAssetBank.ir.payloadLength),
        ),
        throwsStateError,
      );
      expect(pedal.writes.single[1], 0x21);
      expect(pedal.slots[10], _longName);
    },
  );

  test(
    'negative acknowledgement and a changed connection stop the write',
    () async {
      const expected = (slot: 1, occupied: true, name: 'Clean');
      pedal.refuse = true;
      await expectLater(
        write(expected: expected, name: 'Rename'),
        throwsStateError,
      );
      pedal.refuse = false;
      pedal.pending.clear();
      pedal.onChunk = service.invalidateConnection;
      await expectLater(
        write(expected: expected, name: 'Rename'),
        throwsStateError,
      );
      expect(pedal.slots[1], 'Clean');
      expect(pedal.writes, isEmpty);
    },
  );
}
