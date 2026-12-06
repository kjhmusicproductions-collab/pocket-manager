import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonicmaster/device/cfw_preset_session.dart';
import 'package:sonicmaster/device/device_model.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/model/cfw_display_catalog.dart';
import 'package:sonicmaster/model/cfw_studio_models.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/protocol/cfw_asset_frames.dart';
import 'package:sonicmaster/protocol/cfw_live_frames.dart';
import 'package:sonicmaster/protocol/cfw_preset_data.dart';
import 'package:sonicmaster/protocol/crc16_modbus.dart';
import 'package:sonicmaster/protocol/preset_name_codec.dart';
import 'package:sonicmaster/protocol/sysex_chunk_upload.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/names_providers.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/state/preset_storage.dart';
import 'package:sonicmaster/ui/knob_control.dart';
import 'package:sonicmaster/ui/module_editor.dart';
import 'package:sonicmaster/ui/save_preset_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';
import 'package:sonicmaster/ui/tap_tempo_control.dart';

import '../fixtures/preset_state_dumps.dart';
import '../support/silent_transport.dart';
import '../support/sonic_host.dart';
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

List<int> _delaySceneEntry({
  int flags = 0x03,
  int scene1 = 0x05,
  int scene2 = 0x05,
  int model = 0x0b00000b,
  List<double> values = const [30, 42, 0, 99],
}) {
  final bytes = ByteData(8 + values.length * 4)
    ..setUint8(0, 7)
    ..setUint8(1, flags)
    ..setUint8(2, scene1)
    ..setUint8(3, scene2)
    ..setUint32(4, model, Endian.little);
  for (final (i, value) in values.indexed) {
    bytes.setFloat32(8 + i * 4, value, Endian.little);
  }
  return bytes.buffer.asUint8List();
}

Uint8List _delayScenes() =>
    _scenes([..._bothScenes.skip(8), ..._delaySceneEntry()], 2);

String _frame(List<int> bytes) {
  // A DataFrame after MultiPacketReassembler joined all fragments.
  return '8080F00000000100000000'
      '${SysexChunkUpload.hex(bytes.expand(SysexChunkUpload.nibblePair).toList())}'
      'F7';
}

class _Device extends DeviceService {
  _Device() : super(SilentTransport());

  final live = CfwAssetFrames.payload(u01StateDump)!;
  Uint8List scenes = _bothScenes;
  Uint8List? scenesAfterModelChange;
  Uint8List? storedSceneSnapshot;
  bool rejectSceneCopy = false;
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

  void seedDelay(int model, {required int time, int? modeSlot, int mode = 0}) {
    // Flash adds a 20-byte prefix in place of the live command's two bytes.
    for (final (bytes, prefix) in [(live, 0), (original, 18)]) {
      final data = ByteData.sublistView(bytes)
        ..setUint32(prefix + 100 + 4 * 7, model, Endian.little)
        ..setFloat32(
          prefix + 144 + 4 * (7 * 8 + 1),
          time.toDouble(),
          Endian.little,
        );
      if (modeSlot != null) {
        data.setFloat32(
          prefix + 144 + 4 * (7 * 8 + modeSlot),
          mode.toDouble(),
          Endian.little,
        );
      }
    }
  }

  bool get saved => commands.any((wire) {
    final bytes = CfwAssetFrames.payload(wire.toUpperCase());
    return bytes != null && bytes[1] == 0x4a;
  });
  bool get reloaded => commands.length > 2;

  @override
  Future<void> flushWrites() async {}

  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async => SysexChunkUpload.frame(1, 0, [0x12, 0x43, slot - 1, 0, 0, 0]);

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async {
    if (!changedModel) return _frame(live);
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
    if (kind == .storedScenes) {
      if (!storedHasOnOff) return _emptyScenes;
      return storedSceneSnapshot ?? scenes;
    }
    if (kind == .liveScenes && staleScenes) {
      final entry = _bothScenes.sublist(8)..[1] |= 0x80;
      return _scenes(entry, 1);
    }
    if (kind == .liveScenes && reloaded && loseScenes) return _emptyScenes;
    return scenes;
  }

  @override
  Future<bool> sendCfwPresetCommand(String frame) async {
    if (rejectSceneCopy &&
        CfwAssetFrames.payload(frame.toUpperCase())?[1] == 0x33) {
      commands.add(frame);
      return false;
    }
    await sendFrame(frame);
    return !saved || acknowledged;
  }

  @override
  Future<void> sendFrame(String frameHex) async {
    commands.add(frameHex);
    final payload = CfwAssetFrames.payload(frameHex.toUpperCase())!;
    final data = ByteData.sublistView(payload);
    final base = ByteData.sublistView(live);
    if (payload[1] == 0x4a) storedSceneSnapshot = scenes;
    if (payload[1] == 0x33) {
      final module = payload[2];
      final entry = Uint8List.fromList([
        ...payload.sublist(2, 6),
        0,
        0,
        0,
        0,
        ...payload.skip(6),
      ]);
      ByteData.sublistView(entry).setUint32(
        4,
        base.getUint32(100 + 4 * module, Endian.little),
        Endian.little,
      );
      final others = CfwPresetScenes.decode(scenes).modules;
      scenes = _scenes([
        for (final old in others.entries)
          ...old.key == module ? entry : old.value,
      ], others.length);
    }
    if (payload[1] == 0x47) {
      scenes = scenesAfterModelChange ?? scenes;
      final module = data.getUint32(2, Endian.little);
      final wireId = data.getUint32(10, Endian.little);
      base.setUint32(100 + 4 * module, wireId, Endian.little);
      final model = cfwStudioModels.values.singleWhere(
        (model) => model.wireId == wireId,
      );
      for (final parameter in model.definition.params) {
        base.setFloat32(
          144 + 4 * (module * 8 + parameter.algId),
          parameter.defaultValue.toDouble(),
          Endian.little,
        );
      }
    }
    if (payload[1] == 0x48) {
      final module = data.getUint32(2, Endian.little);
      final parameter = data.getUint32(6, Endian.little);
      final value = data.getFloat32(10, Endian.little);
      final offset = 144 + 4 * (module * 8 + parameter);
      final previous = base.getFloat32(offset, Endian.little);
      base.setFloat32(offset, value, Endian.little);
      if (module == 7 &&
          parameter == 7 &&
          ((value.toInt() ^ previous.toInt()) & 2) != 0) {
        base.setFloat32(
          144 + 4 * (7 * 8 + 1),
          value >= 2 ? 4 : 400,
          Endian.little,
        );
      }
    }
  }
}

void main() {
  final assets = loadTestDataAssets();
  late _Device device;
  late CfwPresetSession session;
  late List<Map<String, dynamic>> backups;

  setUp(() {
    device = _Device();
    expect(device.original, hasLength(494));
    session = CfwPresetSession(
      device,
      assets.commands,
      PresetNameCodec(assets.characters),
      settle: Duration.zero,
    );
    backups = [];
  });

  Future<void> save({CfwStudioSceneEdit? sceneEdit}) => session.saveInPlace(
    _slot,
    _name,
    sceneEdit: sceneEdit,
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

  test('native Studio wire packets match CFW selector and float fixtures', () {
    expect(
      buildCfwEffectFrame(5, 0x010000c0),
      '8080f0050700010000000e01010407000500000000000000050000000000000c00000000000001f7',
    );
    expect(
      buildCfwEffectFrame(7, 0x0b0000c0),
      '8080f00f0d00010000000e01010407000700000000000000070000000000000c0000000000000bf7',
    );
    expect(
      buildCfwEffectFrame(8, 0x0c0000c0),
      '8080f0070b00010000000e01010407000800000000000000080000000000000c0000000000000cf7',
    );
    expect(
      buildCfwParameterFrame(5, 0, -4.5),
      '8080f0050300010000000e01010408000500000000000000000000000000000000000009000c00f7',
    );
    expect(
      buildCfwParameterFrame(7, 1, 5),
      '8080f0080a00010000000e0101040800070000000000000001000000000000000000000a000400f7',
    );
    expect(
      buildCfwParameterFrame(8, 2, 62),
      '8080f00d0100010000000e01010408000800000000000000020000000000000000000007080402f7',
    );
  });

  test(
    'all Studio models and edits survive flash readback with both Scenes',
    () async {
      const edited = {5: (0, -4.5), 7: (1, 420), 8: (2, 62)};
      for (final model in cfwStudioModels.values) {
        final module = model.module;
        final (parameter, value) = edited[module]!;
        await session.selectStudioEffect(
          const PresetRef(.user, _slot),
          module,
          buildCfwEffectFrame(module, model.wireId),
        );
        await device.sendFrame(
          buildCfwParameterFrame(module, parameter, value),
        );
      }
      await save();
      final flash = CfwPresetData.fromFlash(
        (await device.requestCfwPresetData(.record, _slot))!,
      );
      for (final model in cfwStudioModels.values) {
        final (parameter, value) = edited[model.module]!;
        expect(flash.modelAt(model.module), model.wireId);
        expect(flash.parameterAt(model.module, parameter), value);
      }
      expect(device.scenes, _bothScenes);
      final opcodes = device.commands.map(
        (f) => CfwAssetFrames.payload(f.toUpperCase())![1],
      );
      expect(opcodes, [
        0x32,
        0x47,
        0x48,
        0x32,
        0x47,
        0x48,
        0x32,
        0x47,
        0x48,
        0x32,
        0x4a,
        0x43,
      ]);
    },
  );

  test(
    'switch-only user Scenes survive a Studio model change and save',
    () async {
      // Both Scenes bypass the delay while Base keeps it on.
      const switches = [7, 0x0b, 0, 0, 0x0f, 0, 0, 0x0b];
      final original = _scenes([..._bothScenes.skip(8), ...switches], 2);
      device.scenes = original;
      device.storedHasOnOff = false;
      device.scenesAfterModelChange = _scenes([
        ..._bothScenes.skip(8),
        7,
        0x8b,
        0,
        0,
        0x0f,
        0,
        0,
        0x0b,
      ], 2);
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      expect(edit!.original.raw, original);
      await save(sceneEdit: edit);
      final flash = CfwPresetData.fromFlash(
        (await device.requestCfwPresetData(.record, _slot))!,
      );
      expect(flash.modelAt(7), 0x0b0000c0);
      expect(
        CfwPresetScenes.decode(device.scenes).sameSettingsAs(edit!.expected),
        isTrue,
      );
      expect(
        (backups.single['presets'] as List).single['scenes'],
        base64Encode(original),
      );
    },
  );

  test(
    'a dropped switch blocks flash when the pedal returns empty stored Scenes',
    () async {
      device.scenes = _scenes([
        ..._bothScenes.skip(8),
        7,
        0x0b,
        0,
        0,
        0x0f,
        0,
        0,
        0x0b,
      ], 2);
      device.storedHasOnOff = false;
      device.scenesAfterModelChange = _bothScenes;
      CfwStudioSceneEdit? edit;
      await expectLater(
        session.selectStudioEffect(
          const PresetRef(.user, _slot),
          7,
          buildCfwEffectFrame(7, 0x0b0000c0),
          rememberEdit: (draft) => edit = draft,
        ),
        throwsStateError,
      );
      expect(edit, isNotNull);
      await expectLater(save(sceneEdit: edit), throwsStateError);
      expect(device.saved, isFalse);
      expect(backups, isEmpty);
    },
  );

  test(
    'a switch matching the edited Base cannot be silently folded on save',
    () async {
      // Scene 2 explicitly enables Delay, which also happens to be on in Base.
      device.scenes = _scenes([7, 0x1b, 0, 0, 0x0f, 0, 0, 0x0b], 1);
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
      );
      await expectLater(
        save(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('matches Base'),
          ),
        ),
      );
      expect(device.saved, isFalse);
      expect(backups, isEmpty);
    },
  );

  test('Scene knob overrides stop a model change before any write', () async {
    final entry = _bothScenes.sublist(8)..[0] = 8;
    device.scenes = _scenes(entry, 1);
    await expectLater(
      session.selectStudioEffect(
        const PresetRef(.user, _slot),
        8,
        buildCfwEffectFrame(8, 0x0c0000c0),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('remove the knob settings in Scene 1 and Scene 2'),
        ),
      ),
    );
    expect(device.commands, isEmpty);
  });

  test('distinct Mix and Feedback in both Delay Scenes reach flash', () async {
    final original = _delayScenes();
    device.scenes = original;
    device.storedSceneSnapshot = original;
    CfwStudioSceneEdit? edit;
    final migrated = await session.selectStudioEffect(
      const PresetRef(.user, _slot),
      7,
      buildCfwEffectFrame(7, 0x0b0000c0),
      rememberEdit: (draft) => edit = draft,
    );
    expect(migrated, isTrue);
    expect(device.saved, isFalse);
    expect(
      device.commands.last,
      '8080f00400000100000106010103030007000300050005000000000f00040100000000020804020000000000000000000000000c060402f7',
    );
    expect(device.storedSceneSnapshot, original);
    expect(
      CfwPresetScenes.decode(device.scenes).modules[7],
      _delaySceneEntry(model: 0x0b0000c0),
    );

    await save(sceneEdit: edit);
    final flash = CfwPresetData.fromFlash(
      (await device.requestCfwPresetData(.record, _slot))!,
    );
    expect(flash.modelAt(7), 0x0b0000c0);
    expect(flash.parameterAt(7, 0), 12);
    expect(flash.parameterAt(7, 2), 30);
    expect(CfwPresetScenes.decode(device.storedSceneSnapshot!).modules, {
      3: _bothScenes.sublist(8),
      7: _delaySceneEntry(model: 0x0b0000c0),
    });
    final saved = (backups.single['presets'] as List).single;
    expect(saved['scenes'], base64Encode(original));
    expect(saved['record'], base64Encode(device.original));
  });

  test('sparse Scene masks leave the unedited control tied to Base', () async {
    device.scenes = _scenes(
      _delaySceneEntry(flags: 1, scene1: 1, scene2: 4, values: const [56, 71]),
      1,
    );
    device.storedSceneSnapshot = device.scenes;
    CfwStudioSceneEdit? edit;
    await session.selectStudioEffect(
      const PresetRef(.user, _slot),
      7,
      buildCfwEffectFrame(7, 0x0b0000c0),
      rememberEdit: (draft) => edit = draft,
    );
    await save(sceneEdit: edit);
    expect(
      CfwPresetScenes.decode(device.storedSceneSnapshot!).modules[7],
      _delaySceneEntry(
        flags: 1,
        scene1: 1,
        scene2: 4,
        model: 0x0b0000c0,
        values: const [56, 71],
      ),
    );
    final flash = CfwPresetData.fromFlash(
      (await device.requestCfwPresetData(.record, _slot))!,
    );
    expect(flash.parameterAt(7, 0), 12);
    expect(flash.parameterAt(7, 2), 30);
  });

  test(
    'both free-running Scene Time overrides survive in milliseconds',
    () async {
      const values = [35.0, 490.0, 620.0, 71.0];
      device.scenes = _scenes(
        _delaySceneEntry(scene1: 0x03, scene2: 0x06, values: values),
        1,
      );
      device.storedSceneSnapshot = device.scenes;
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      await save(sceneEdit: edit);
      expect(
        CfwPresetScenes.decode(device.storedSceneSnapshot!).modules[7],
        _delaySceneEntry(
          scene1: 0x03,
          scene2: 0x06,
          model: 0x0b0000c0,
          values: values,
        ),
      );
      final flash = CfwPresetData.fromFlash(
        (await device.requestCfwPresetData(.record, _slot))!,
      );
      expect(flash.parameterAt(7, 1), 400);
      expect(flash.parameterAt(7, 7), 0);
    },
  );

  test('stock Delay Sync keeps dotted and triplet notes per Scene', () async {
    device.seedDelay(0x0b00000b, time: 4, modeSlot: 3, mode: 1);
    device.scenes = _scenes(
      _delaySceneEntry(scene1: 2, scene2: 2, values: const [8, 9]),
      1,
    );
    final originalScenes = device.scenes;
    device.storedSceneSnapshot = originalScenes;
    CfwStudioSceneEdit? edit;
    await session.selectStudioEffect(
      const PresetRef(.user, _slot),
      7,
      buildCfwEffectFrame(7, 0x0b0000c0),
      rememberEdit: (draft) => edit = draft,
    );
    expect(
      device.commands.indexOf(buildCfwParameterFrame(7, 7, 2)),
      lessThan(device.commands.indexOf(buildCfwParameterFrame(7, 1, 4))),
    );
    await save(sceneEdit: edit);
    expect(
      CfwPresetScenes.decode(device.storedSceneSnapshot!).modules[7],
      _delaySceneEntry(
        scene1: 2,
        scene2: 2,
        model: 0x0b0000c0,
        values: const [8, 9],
      ),
    );
    final flash = CfwPresetData.fromFlash(
      (await device.requestCfwPresetData(.record, _slot))!,
    );
    expect(flash.parameterAt(7, 1), 4);
    expect(flash.parameterAt(7, 7), 2);
    expect(
      (backups.single['presets'] as List).single['scenes'],
      base64Encode(originalScenes),
    );
  });

  test(
    'Sweep Delay Sync maps to Studio slot 7 while each Scene keeps its unit',
    () async {
      device.seedDelay(0x0b000006, time: 5, modeSlot: 6, mode: 1);
      device.scenes = _scenes(
        _delaySceneEntry(
          model: 0x0b000006,
          scene1: 0x42,
          scene2: 2,
          values: const [775, 0, 6],
        ),
        1,
      );
      device.storedSceneSnapshot = device.scenes;
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      // Both scenes have different time units, and the moved Sync field is
      // after Time in the Scene 1 wire mask.
      expect(
        CfwPresetScenes.decode(device.scenes).modules[7],
        _delaySceneEntry(
          model: 0x0b0000c0,
          scene1: 0x82,
          scene2: 2,
          values: const [775, 0, 6],
        ),
      );
      await save(sceneEdit: edit);
      expect(
        CfwPresetScenes.decode(device.storedSceneSnapshot!).modules[7],
        _delaySceneEntry(
          model: 0x0b0000c0,
          scene1: 0x82,
          scene2: 2,
          values: const [775, 0, 6],
        ),
      );
    },
  );

  test(
    'native pending Sync keeps the quarter note and inherited millisecond Scene',
    () async {
      device.seedDelay(0x0b0000c5, time: 600, modeSlot: 7, mode: 3);
      device.scenes = _scenes(
        _delaySceneEntry(
          model: 0x0b0000c5,
          scene1: 0x80,
          scene2: 2,
          values: const [1, 8],
        ),
        1,
      );
      device.storedSceneSnapshot = device.scenes;
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      await save(sceneEdit: edit);
      final flash = CfwPresetData.fromFlash(
        (await device.requestCfwPresetData(.record, _slot))!,
      );
      expect(flash.parameterAt(7, 1), 4);
      expect(flash.parameterAt(7, 7), 3);
      expect(
        CfwPresetScenes.decode(device.storedSceneSnapshot!).modules[7],
        _delaySceneEntry(
          model: 0x0b0000c0,
          scene1: 0x82,
          scene2: 2,
          values: const [600, 1, 8],
        ),
      );
    },
  );

  test(
    'a Scene above the Studio Delay ms limit stops before model change',
    () async {
      device.seedDelay(0x0b0000c5, time: 600, modeSlot: 7, mode: 0);
      device.scenes = _scenes(
        _delaySceneEntry(
          model: 0x0b0000c5,
          scene1: 0,
          scene2: 2,
          values: const [1800],
        ),
        1,
      );
      await expectLater(
        session.selectStudioEffect(
          const PresetRef(.user, _slot),
          7,
          buildCfwEffectFrame(7, 0x0b0000c0),
          rememberEdit: (_) =>
              fail('out-of-range Time must stop the migration'),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Scene 2 Delay Time'),
          ),
        ),
      );
      expect(
        device.commands.map(
          (wire) => CfwAssetFrames.payload(wire.toUpperCase())![1],
        ),
        [0x32],
      );
    },
  );

  test(
    'changing Base Sync cannot save incompatible inherited Scene Time',
    () async {
      device.scenes = _scenes(
        _delaySceneEntry(scene1: 2, scene2: 2, values: const [490, 770]),
        1,
      );
      device.storedSceneSnapshot = device.scenes;
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      await device.sendFrame(buildCfwParameterFrame(7, 7, 2));
      await expectLater(
        save(sceneEdit: edit),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Scene 1 Delay Time'),
          ),
        ),
      );
      expect(device.saved, isFalse);
    },
  );

  test(
    'unsupported Scene Delay controls stop before selecting Studio Delay',
    () async {
      device.scenes = _scenes(
        _delaySceneEntry(scene1: 0x11, scene2: 0, values: const [30, 1]),
        1,
      );
      await expectLater(
        session.selectStudioEffect(
          const PresetRef(.user, _slot),
          7,
          buildCfwEffectFrame(7, 0x0b0000c0),
          rememberEdit: (_) => fail('partial migration planned'),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('also change other Delay controls'),
          ),
        ),
      );
      expect(
        device.commands.map(
          (wire) => CfwAssetFrames.payload(wire.toUpperCase())![1],
        ),
        [0x32],
      );
    },
  );

  test(
    'a rejected Scene write can never flash the partial model change',
    () async {
      device.scenes = _delayScenes();
      device.storedSceneSnapshot = device.scenes;
      device.rejectSceneCopy = true;
      CfwStudioSceneEdit? edit;
      await expectLater(
        session.selectStudioEffect(
          const PresetRef(.user, _slot),
          7,
          buildCfwEffectFrame(7, 0x0b0000c0),
          rememberEdit: (draft) => edit = draft,
        ),
        throwsStateError,
      );
      expect(edit, isNotNull);
      await expectLater(save(sceneEdit: edit), throwsStateError);
      expect(device.saved, isFalse);
      expect(backups, isEmpty);
    },
  );

  test(
    'moving a Base knob onto a migrated Scene value is rejected before Save',
    () async {
      device.scenes = _delayScenes();
      device.storedSceneSnapshot = device.scenes;
      CfwStudioSceneEdit? edit;
      await session.selectStudioEffect(
        const PresetRef(.user, _slot),
        7,
        buildCfwEffectFrame(7, 0x0b0000c0),
        rememberEdit: (draft) => edit = draft,
      );
      await device.sendFrame(buildCfwParameterFrame(7, 0, 30));
      await expectLater(
        save(sceneEdit: edit),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Scene 1 has a Delay value'),
          ),
        ),
      );
      expect(device.saved, isFalse);
    },
  );

  test('an unverified Base edit stops before backup and flash write', () async {
    await expectLater(
      session.saveInPlace(
        _slot,
        _name,
        persistBackup: (_) async => fail('backup started too soon'),
        verifyEdits: (_) => throw StateError('Studio Verb readback differs'),
      ),
      throwsStateError,
    );
    expect(device.saved, isFalse);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(320, 568),
    const Size(768, 1024),
    const Size(568, 320),
  ]) {
    testWidgets('Studio picker, controls and Save at $size', (tester) async {
      SharedPreferences.setMockInitialValues({});
      device.scenes = _delayScenes();
      device.storedSceneSnapshot = device.scenes;
      const preset = PresetRef(.user, _slot);
      final selectedModule = ValueNotifier(5);
      addTearDown(selectedModule.dispose);
      late BuildContext editorContext;
      late WidgetRef editorRef;
      await pumpSonicHost(
        tester,
        size: size,
        overrides: [
          dataAssetsProvider.overrideWith((_) => withCfwDisplayCatalog(assets)),
          deviceServiceProvider.overrideWithValue(device),
          effectiveDeviceModelProvider.overrideWith(
            (_) => DeviceModel.pocketMaster,
          ),
          firmwareProfileProvider.overrideWith((_) => .pocketMasterCfw),
          connectionStateProvider.overrideWith((_) => true),
          detectedCfwVersionProvider.overrideWith((_) => '1.1.5'),
          currentPresetProvider.overrideWith((_) => preset),
          presetNamesProvider.overrideWith((_) => {preset: _name}),
        ],
        home: Consumer(
          builder: (context, ref, _) {
            editorContext = context;
            editorRef = ref;
            return ValueListenableBuilder(
              valueListenable: selectedModule,
              builder: (_, module, _) => SingleChildScrollView(
                key: ValueKey(module),
                child: ModuleEditor(module),
              ),
            );
          },
        ),
      );
      final container = ProviderScope.containerOf(editorContext);
      applyDecodedDump(
        editorRef,
        container.read(dataAssetsProvider).requireValue,
        u01StateDump,
      );
      await tester.pumpAndSettle();
      for (final model in cfwStudioModels.values) {
        final id = model.definition.id;
        final name = model.definition.name;
        selectedModule.value = model.module;
        await tester.pumpAndSettle();
        final picker = find.byType(SonicDropdown<int>).first;
        expect(picker.hitTestable(), findsOneWidget);
        await tester.tap(picker);
        await tester.pumpAndSettle();
        final option = find.text(name);
        expect(option, findsOneWidget);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        expect(option.hitTestable(), findsOneWidget);
        await _capture(tester, '${size.width.toInt()}-menu-$id');
        final row = find
            .ancestor(of: option, matching: find.byType(GestureDetector))
            .first;
        expect(tester.widget<GestureDetector>(row).onTap, isNotNull);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          container.read(currentSelectedEffectsProvider)[model.module],
          id,
          reason:
              "${container.read(presetLoadStatusProvider)} ${device.commands.length} packets • busy ${container.read(presetLoadingProvider)}",
        );
        expect(
          find.text('Edits Base. Scene overrides are preserved.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        switch (id) {
          case 504:
            final bass = find.byWidgetPredicate(
              (w) => w is KnobControl && w.label == 'Bass',
            );
            final control = tester.widget<KnobControl>(bass);
            expect(control.step, 0.5);
            final readout = find.descendant(
              of: bass,
              matching: find.text('0 dB'),
            );
            await tester.ensureVisible(readout);
            await tester.tap(readout);
            await tester.pump(const Duration(milliseconds: 50));
            await tester.tap(readout);
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(EditableText), '-4.5');
            await tester.testTextInput.receiveAction(TextInputAction.done);
            await tester.pumpAndSettle();
            expect(container.read(currentParametersProvider)[5]![0], -4.5);
            expect(find.text('-4.5 dB'), findsOneWidget);
          case 751:
            expect(container.read(currentParametersProvider)[7]![0], 12);
            expect(container.read(currentParametersProvider)[7]![2], 30);
            expect(
              container.read(presetLoadStatusProvider),
              contains('Scene Mix, Feedback, Time and Sync preserved'),
            );
            expect(find.byType(TapTempoControl), findsOneWidget);
            final mode = find.byWidgetPredicate(
              (w) =>
                  w is SonicDropdown<int> &&
                  w.items.any((i) => i.label == 'Both'),
            );
            await tester.ensureVisible(mode);
            await tester.tap(mode);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Both'));
            await tester.pumpAndSettle();
            expect(container.read(currentParametersProvider)[7]![1], 4);
            expect(find.byType(TapTempoControl), findsNothing);
            expect(find.text('1/4'), findsOneWidget);
            final division = find.byWidgetPredicate(
              (w) =>
                  w is SonicDropdown<int> &&
                  w.items.any((i) => i.label == '1/4D'),
            );
            await tester.ensureVisible(division);
            await tester.tap(division);
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.text('1/4D'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('1/4D'));
            await tester.pumpAndSettle();
            expect(container.read(currentParametersProvider)[7]![1], 5);
          case 851:
            final decay = find.byWidgetPredicate(
              (w) => w is KnobControl && w.label == 'Decay',
            );
            tester.widget<KnobControl>(decay).onChanged(62);
            await tester.pumpAndSettle();
            expect(container.read(currentParametersProvider)[8]![2], 62);
        }
        await _capture(tester, '${size.width.toInt()}-studio-$id');
      }
      expect(find.text('Studio Verb').hitTestable(), findsOneWidget);
      final saving = showSavePresetDialog(editorContext);
      await tester.pumpAndSettle();
      expect(find.text('Save to P01'), findsOneWidget);
      final button = find.widgetWithText(SonicButton, 'Save');
      expect(button.hitTestable(), findsOneWidget);
      await _capture(tester, '${size.width.toInt()}-save');
      final storage = await container.read(presetStorageProvider.future);
      await tester.tap(button);
      for (var tick = 0; tick < 10; tick++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.byType(SavePresetDialog), findsNothing);
      expect(await saving, isTrue);
      expect(container.read(presetModifiedProvider), isFalse);
      expect(storage.read()['cfwRecovery'], hasLength(1));
      final flash = CfwPresetData.fromFlash(
        (await device.requestCfwPresetData(.record, 1))!,
      );
      expect(flash.parameterAt(5, 0), -4.5);
      expect(flash.parameterAt(7, 1), 5);
      expect(flash.parameterAt(8, 2), 62);
      expect(CfwPresetScenes.decode(device.storedSceneSnapshot!).modules, {
        3: _bothScenes.sublist(8),
        7: _delaySceneEntry(model: 0x0b0000c0),
      });
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.text('Studio Verb').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, '${size.width.toInt()}-saved-restored');
    });
  }

  test('scene reader rejects truncated or corrupted content', () {
    expect(
      () => CfwPresetScenes.decode(_bothScenes.sublist(0, 10)),
      throwsFormatException,
    );
    final corrupt = Uint8List.fromList(_bothScenes)..[13] ^= 1;
    expect(() => CfwPresetScenes.decode(corrupt), throwsFormatException);
  });
}

Future<void> _capture(WidgetTester tester, String name) async {
  final evidence = Platform.environment['PM_STUDIO_EVIDENCE'];
  if (evidence == null) return;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.single;
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    try {
      final data = (await image.toByteData(format: ImageByteFormat.png))!;
      await File('$evidence/$name.png').writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
