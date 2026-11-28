import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_model.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/preset_rename.dart';
import 'package:sonicmaster/device/preset_session.dart';
import 'package:sonicmaster/device/preset_transaction.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/model/data_assets.dart';
import 'package:sonicmaster/model/preset_json.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/protocol/preset_name_codec.dart';

import '../fixtures/name_dumps.dart';
import '../fixtures/preset_state_dumps.dart';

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

class _Service extends DeviceService {
  _Service(this.dump) : super(_Transport());
  String dump;
  String nameDump = presetNamesDump;
  final frames = <String>[];
  bool ack = true;
  int nameReads = 0;
  int missingNameReplies = 0;
  bool rejectSelection = false;
  @override
  Future<String?> requestPresetNames({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    nameReads++;
    return nameReads <= missingNameReplies ? null : nameDump;
  }

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async => dump;
  @override
  Future<bool> sendAndAwaitAck(
    String frameHex, {
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    frames.add(frameHex);
    return ack && !(rejectSelection && frames.length > 1);
  }
}

void main() {
  late DataAssets data;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    data = await DataAssets.load();
  });
  test('真實 dump 能完整擷取並產生無缺漏的匯入計畫', () async {
    for (final dump in [
      u01StateDump,
      u02StateDump,
      p12StateDump,
      p05StateDump,
      p09StateDump,
    ]) {
      final session = PresetSession(
        _Service(dump),
        data,
        DeviceModel.smartBox,
        settle: Duration.zero,
      );
      final snapshot = await session.capture('Test');
      final preset = importedPresetFromJson(snapshot.document, data);
      expect(preset.warnings, isEmpty);
      expect(session.plan(preset), isNotEmpty);
      expect(preset.presetName, 'Test');
      expect(preset.fs1Mask, isNotNull);
    }
  });

  test('Export → JSON → Import round trip 保留所有音色欄位與腳踏指派', () async {
    final session = PresetSession(
      _Service(u01StateDump),
      data,
      DeviceModel.smartBox,
      settle: Duration.zero,
    );
    final snapshot = await session.capture('QA Clean');
    final doc =
        jsonDecode(jsonEncode(snapshot.document)) as Map<String, dynamic>;
    validateCompletePreset(importedPresetFromJson(doc, data), data);
    assertSamePreset(snapshot.document, doc);
    if (const bool.fromEnvironment('WRITE_QA_FIXTURE')) {
      final file = File('../docs/qa/QA_Clean.synthetic.json');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
    }
  });
  test('缺少模組、參數、重複 chain 與超出音量尺度都在寫入前拒絕', () async {
    final session = PresetSession(
      _Service(u01StateDump),
      data,
      DeviceModel.smartBox,
    );
    final snapshot = await session.capture('Test');
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (doc) => (doc['modules'] as Map).remove('FX1'),
      (doc) => ((doc['modules']['NR']['parameters']) as Map).clear(),
      (doc) => doc['signalChain'][0] = doc['signalChain'][1],
      (doc) => doc['presetVolume'] = 200,
      (doc) => doc['ampMode'] = 'Unknown',
    ]) {
      final doc = snapshot.document;
      mutate(doc);
      expect(
        () => validateCompletePreset(importedPresetFromJson(doc, data), data),
        throwsFormatException,
      );
    }
  });
  test('同槽保存必須經重新選取、內容比對及名稱讀回才成功', () async {
    final service = _Service(u01StateDump);
    final session = PresetSession(
      service,
      data,
      DeviceModel.smartBox,
      settle: Duration.zero,
    );
    final name = (await session.readNames())[const PresetRef(.user, 1)]!;
    final snapshot = await session.capture(name);
    await session.saveVerified(1, name, snapshot);
    expect(service.frames, hasLength(2));
  });
  test(
    'Rename backs up the old name and sends only select/save/select',
    () async {
      final service = _Service(u01StateDump);
      final session = PresetSession(
        service,
        data,
        DeviceModel.smartBox,
        settle: Duration.zero,
      );
      final oldName = (await session.readNames())[const PresetRef(.user, 1)]!;
      var backedUp = false;
      // Same name allows the fixed name-dump fixture to verify successfully.
      await renameStoredPreset(
        session,
        1,
        oldName,
        persistBackup: (archive) async {
          expect(archive.slots[1]!['presetName'], oldName);
          expect(archive.slots[1]!['modules'], isNotEmpty);
          expect(service.frames, hasLength(1)); // Nothing saved before backup.
          backedUp = true;
          return 'qa-recovery';
        },
      );
      expect(backedUp, isTrue);
      expect(service.frames, hasLength(3));
      expect(service.frames.first, service.frames.last);
      // No effect selection, enable toggle or parameter write occurred.
    },
  );
  test('Rename stops before saving when recovery persistence fails', () async {
    final service = _Service(u01StateDump);
    final session = PresetSession(
      service,
      data,
      DeviceModel.smartBox,
      settle: Duration.zero,
    );
    await expectLater(
      renameStoredPreset(
        session,
        1,
        'QA Name',
        persistBackup: (_) async => throw StateError('storage unavailable'),
      ),
      throwsStateError,
    );
    expect(service.frames, hasLength(1));
  });
  test(
    'Rename verifies a new name while preserving the complete tone',
    () async {
      final service = _Service(u01StateDump);
      final session = PresetSession(
        service,
        data,
        DeviceModel.smartBox,
        settle: Duration.zero,
      );
      final original = await session.capture('Original');
      const newName = 'QA Name';
      final encoded = PresetNameCodec(data.characters).encodeForSave(newName);
      await renameStoredPreset(
        session,
        1,
        newName,
        persistBackup: (archive) async {
          expect(archive.slots[1]!['presetName'], isNot(newName));
          assertSamePreset(original.document, archive.slots[1]!);
          service.nameDump = presetNamesDump.replaceRange(46, 86, encoded);
          return 'qa-name-backup';
        },
      );
      expect(service.frames, hasLength(3));
      expect(service.frames[1].toUpperCase(), contains(encoded.toUpperCase()));
      assertSamePreset(
        original.document,
        (await session.capture(newName)).document,
      );
    },
  );
  test(
    'Rename refuses a physical tone edit during backup without a save',
    () async {
      final service = _Service(u01StateDump);
      final session = PresetSession(
        service,
        data,
        DeviceModel.smartBox,
        settle: Duration.zero,
      );
      await expectLater(
        renameStoredPreset(
          session,
          1,
          'QA Name',
          persistBackup: (_) async {
            service.dump = u02StateDump;
            return 'qa-safe-original';
          },
        ),
        throwsA(
          isA<PresetWriteFailure>().having(
            (e) => e.backupId,
            'backup retained',
            'qa-safe-original',
          ),
        ),
      );
      expect(service.frames, hasLength(1)); // Only select; no flash save.
    },
  );
  test('連線 epoch 改變後停止後續命令', () async {
    final service = _Service(u01StateDump);
    final session = PresetSession(service, data, DeviceModel.smartBox);
    service.invalidateConnection();
    await expectLater(
      session.select(const PresetRef(.user, 1)),
      throwsStateError,
    );
    expect(service.frames, isEmpty);
  });
  test('名稱多封包逾時可重讀，第三次完整回覆才允許使用', () async {
    final service = _Service(u01StateDump)..missingNameReplies = 2;
    final names = await PresetSession(
      service,
      data,
      DeviceModel.smartBox,
    ).readNames();
    expect(service.nameReads, 3);
    expect(names.keys.where((p) => p.bank == .user), hasLength(50));
    expect(service.frames, isEmpty); // Reads never start a destination write.
  });
  test('未知設備不會建立寫入計畫', () async {
    final snapshot = await PresetSession(
      _Service(u01StateDump),
      data,
      DeviceModel.smartBox,
    ).capture('Test');
    expect(
      () => PresetSession(
        _Service(u01StateDump),
        data,
        DeviceModel.unknown,
      ).plan(importedPresetFromJson(snapshot.document, data)),
      throwsStateError,
    );
  });
  test('同槽儲存也必須重新選取，選取失敗不能顯示成功', () async {
    final service = _Service(u01StateDump);
    final session = PresetSession(
      service,
      data,
      DeviceModel.smartBox,
      settle: Duration.zero,
    );
    final snapshot = await session.capture('Test');
    service.rejectSelection = true;
    await expectLater(
      session.saveVerified(1, 'Test', snapshot),
      throwsStateError,
    );
    expect(service.frames.length, 2);
  });
  test('不能將不完整 dump 當作可還原的備份', () async {
    await expectLater(
      PresetSession(
        _Service('8080F0F7'),
        data,
        DeviceModel.smartBox,
      ).capture('Test'),
      throwsStateError,
    );
  });
  test('讀回比較包含腳踏開關與參數，且不受 Map 插入順序影響', () {
    assertSamePreset(
      {
        'modules': {'a': 1, 'b': 2},
        'presetName': 'A',
      },
      {
        'presetName': 'B',
        'modules': {'b': 2, 'a': 1.0},
      },
    );
    expect(
      () => assertSamePreset(
        {
          'footswitches': {'fs1Mask': 128},
        },
        {
          'footswitches': {'fs1Mask': 0},
        },
      ),
      throwsStateError,
    );
  });
}
