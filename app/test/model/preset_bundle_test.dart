import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/preset_archive.dart';
import 'package:sonicmaster/model/preset_bundle.dart';

void main() {
  PresetArchive bank() => PresetArchive(
    deviceModel: 'pocketMaster',
    slots: {
      1: {
        'presetName': 'QA Clean',
        'externalAssets': [
          {'effectId': 416, 'name': 'QA IR'},
          {'effectId': 901, 'name': 'QA NAM'},
        ],
      },
    },
  );
  test(
    'one bundle preserves originals, mappings and preset data through JSON',
    () {
      final original = Uint8List.fromList([1, 2, 3, 4]);
      final asset = BundleAsset(name: 'QA.wav', bytes: original, effectId: 416);
      original[0] = 255;
      final bundle = PresetBundle(bank(), [asset]);
      final restored = PresetBundle.fromJson(
        jsonDecode(jsonEncode(bundle.toJson())) as Map<String, dynamic>,
      );
      expect(restored.assets.single.bytes, [1, 2, 3, 4]);
      expect(restored.assets.single.effectId, 416);
      expect(restored.presets.slots, bundle.presets.slots);
      expect(restored.missingReferencedAssets, {901});
      expect(restored.toJson()['hardwareAssetAudioRead'], isFalse);
    },
  );
  test('public synthetic bundle opens with exact original bytes', () {
    final doc =
        jsonDecode(
              File('../docs/qa/QA_Bundle.synthetic.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final bundle = PresetBundle.fromJson(doc);
    expect(bundle.assets.single.bytes.take(4), [82, 73, 70, 70]);
    expect(bundle.presets.slots.length, 1);
    expect(bundle.missingReferencedAssets, isEmpty);
  });
  test('corrupt audio, preset or manifest is refused', () {
    final bundle = PresetBundle(bank(), [
      BundleAsset(
        name: 'QA.nam',
        bytes: Uint8List.fromList([1]),
        effectId: 901,
      ),
    ]);
    for (final mutate in <void Function(Map<String, dynamic>)>[
      (d) => d['originalFiles'][0]['data'] = base64Encode([99]),
      (d) => d['presets']['slots']['1']['presetName'] = 'Corrupt',
      (d) => d['originalFiles'][0]['effectId'] = 902,
      (d) => d['hardwareAssetAudioRead'] = true,
    ]) {
      final doc =
          jsonDecode(jsonEncode(bundle.toJson())) as Map<String, dynamic>;
      mutate(doc);
      expect(() => PresetBundle.fromJson(doc), throwsFormatException);
    }
  });
  test('duplicate slots and unsafe original filenames are rejected', () {
    final bytes = Uint8List.fromList([1]);
    expect(
      () => BundleAsset(name: '../QA.wav', bytes: bytes),
      throwsFormatException,
    );
    expect(
      () => BundleAsset(name: 'QA.exe', bytes: bytes),
      throwsFormatException,
    );
    expect(
      () => PresetBundle(bank(), [
        BundleAsset(name: 'A.wav', bytes: bytes, effectId: 416),
        BundleAsset(name: 'B.wav', bytes: bytes, effectId: 416),
      ]),
      throwsFormatException,
    );
  });
}
