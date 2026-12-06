import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/cfw_preset_session.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/protocol/cfw_asset_frames.dart';
import 'package:sonicmaster/protocol/cfw_preset_data.dart';
import 'package:sonicmaster/protocol/crc16_modbus.dart';
import 'package:sonicmaster/protocol/preset_name_codec.dart';
import 'package:sonicmaster/protocol/sysex_chunk_upload.dart';

import '../fixtures/preset_state_dumps.dart';
import '../support/silent_transport.dart';
import '../support/test_assets.dart';

const _slot = 1;
const _name = 'Stage Lead';

Uint8List _scenes(List<int> entries, int count) {
  final bytes = Uint8List.fromList([
    0x53,
    0x43,
    2,
    count,
    0,
    0,
    0,
    0,
    ...entries,
  ]);
  ByteData.sublistView(bytes)
    ..setUint16(4, bytes.length, Endian.little)
    ..setUint16(6, Crc16Modbus.ofBytes(entries), Endian.little);
  return bytes;
}

final _emptyScenes = _scenes([], 0);
final _bothScenes = _scenes([
  3,
  0x07,
  1,
  2,
  1,
  2,
  3,
  4,
  0,
  0,
  0x80,
  0x3f,
  0,
  0,
  0,
  0x40,
], 1);

String _frame(List<int> bytes) {
  // A DataFrame after MultiPacketReassembler joined all fragments.
  return '8080F00000000100000000'
      '${SysexChunkUpload.hex(bytes.expand(SysexChunkUpload.nibblePair).toList())}'
      'F7';
}

class _Device extends DeviceService {
  _Device() : super(SilentTransport());

  final live = CfwAssetFrames.payload(u01StateDump)!;
  late final original = Uint8List.fromList([
    0xff,
    0xff,
    0xff,
    0xff,
    ...'Original'.codeUnits,
    ...List.filled(8, 0),
    ...live.skip(2),
  ]);
  final commands = <String>[];
  bool acknowledged = true;
  bool corruptFlash = false;
  bool loseScenes = false;
  bool storedHasOnOff = true;
  bool staleScenes = false;
  bool changedModel = false;
  int missedPostSaveReads = 0;
  int slot = _slot;

  bool get saved => commands.any((wire) {
    final bytes = CfwAssetFrames.payload(wire.toUpperCase());
    return bytes != null && bytes[1] == 0x4a;
  });
  bool get reloaded => commands.length > 2;

  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async => SysexChunkUpload.frame(1, 0, [0x12, 0x43, slot - 1, 0, 0, 0]);

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async {
    if (!changedModel) return u01StateDump;
    // The amp at index 3 in tag 3003 has a different model in the edit buffer.
    final model = Uint8List.fromList(live)..[100 + 12] ^= 1;
    return _frame(model);
  }

  @override
  Future<Uint8List?> requestCfwPresetData(
    CfwPresetRead kind,
    int slot, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (kind == .record) {
      if (!saved) return original;
      if (missedPostSaveReads > 0) {
        missedPostSaveReads--;
        return null;
      }
      final record = Uint8List.fromList([
        ...original.take(4),
        ..._name.codeUnits,
        ...List.filled(16 - _name.length, 0),
        ...live.skip(2),
      ]);
      if (corruptFlash) record[20 + 56] ^= 1;
      return record;
    }
    if (kind == .storedScenes && !storedHasOnOff) return _emptyScenes;
    if (kind == .liveScenes && staleScenes) {
      final entry = _bothScenes.sublist(8)..[1] |= 0x80;
      return _scenes(entry, 1);
    }
    if (kind == .liveScenes && reloaded && loseScenes) return _emptyScenes;
    return _bothScenes;
  }

  @override
  Future<bool> sendCfwPresetCommand(String frame) async {
    commands.add(frame);
    return !saved || acknowledged;
  }
}

void main() {
  final assets = loadTestDataAssets();
  late _Device device;
  late CfwPresetSession session;
  late List<Map<String, dynamic>> backups;

  setUp(() {
    device = _Device();
    session = CfwPresetSession(
      device,
      assets.commands,
      PresetNameCodec(assets.characters),
      settle: Duration.zero,
    );
    backups = [];
  });

  Future<void> save() => session.saveInPlace(
    _slot,
    _name,
    persistBackup: (backup) async {
      expect(device.saved, isFalse);
      backups.add(backup);
      return 'backup-1';
    },
  );

  test(
    'native current-slot save verifies raw Base plus both Scene overrides',
    () async {
      device.storedHasOnOff = false; // The documented 12 34 on/off fallback.
      await save();
      final commands = device.commands
          .map((wire) => CfwAssetFrames.payload(wire.toUpperCase())!.take(2))
          .toList();
      expect(commands, [
        [0x11, 0x32],
        [0x11, 0x4a],
        [0x11, 0x43],
      ]);
      expect(backups.single['type'], 'sonicmaster-cfw-backup');
      final entry = (backups.single['presets'] as List).single as Map;
      expect(entry['name'], 'Original');
      expect(entry['scenes'], isNotEmpty);
      expect(entry['scenesSha256'], hasLength(64));
    },
  );

  test('late flash readback is retried without repeating the save', () async {
    device.missedPostSaveReads = 1;
    await save();
    final saveFrames = device.commands.where(
      (frame) => CfwAssetFrames.payload(frame.toUpperCase())?[1] == 0x4a,
    );
    expect(saveFrames, hasLength(1));
    expect(backups, hasLength(1));
    expect(device.reloaded, isTrue);
  });

  test(
    'wrong active slot, changed scene model and stale Scenes block flash writes',
    () async {
      device.slot = 2;
      await expectLater(save(), throwsStateError);
      expect(device.commands, isEmpty);

      device.slot = _slot;
      device.changedModel = true;
      await expectLater(save(), throwsStateError);
      expect(device.saved, isFalse);

      device.changedModel = false;
      device.staleScenes = true;
      await expectLater(save(), throwsStateError);
      expect(device.saved, isFalse);
      expect(backups, isEmpty);
    },
  );

  test(
    'failed local backup, rejected save and mismatched flash stop before reload',
    () async {
      await expectLater(
        session.saveInPlace(
          _slot,
          _name,
          persistBackup: (_) async => throw StateError('disk full'),
        ),
        throwsStateError,
      );
      expect(device.saved, isFalse);

      device.commands.clear();
      device.acknowledged = false;
      await expectLater(
        save(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('backup-1'),
          ),
        ),
      );
      expect(device.reloaded, isFalse);

      device.commands.clear();
      device.acknowledged = true;
      device.corruptFlash = true;
      await expectLater(save(), throwsStateError);
      expect(device.reloaded, isFalse);
    },
  );

  test(
    'loss of a Scene on/off override on reload surfaces a recovery error',
    () async {
      device.loseScenes = true;
      await expectLater(
        save(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Scene readback differs'),
          ),
        ),
      );
    },
  );

  test('scene reader rejects truncated or corrupted content', () {
    expect(
      () => CfwPresetScenes.decode(_bothScenes.sublist(0, 10)),
      throwsFormatException,
    );
    final corrupt = Uint8List.fromList(_bothScenes)..[13] ^= 1;
    expect(() => CfwPresetScenes.decode(corrupt), throwsFormatException);
  });
}
