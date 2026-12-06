import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/preset_bundle.dart';
import 'package:sonicmaster/state/asset_library.dart';

void main() {
  test('preserves originals in all documented CFW slot positions', () {
    final library = {
      'IR/10': BundleAsset(
        name: 'Cab.wav',
        bytes: Uint8List.fromList([0, 1, 2]),
      ),
      'Clone/10': BundleAsset(
        name: 'Head.clo',
        bytes: Uint8List.fromList([3, 4, 5]),
      ),
    };
    final roundTrip = decodeAssetLibrary(encodeAssetLibrary(library));
    expect(roundTrip.keys, unorderedEquals(library.keys));
    for (final key in library.keys) {
      expect(roundTrip[key]!.name, library[key]!.name);
      expect(roundTrip[key]!.bytes, library[key]!.bytes);
    }
  });

  test('rejects changed content and invalid slot mappings', () {
    final original = BundleAsset(
      name: 'Cab.wav',
      bytes: Uint8List.fromList([1]),
    );
    final encoded = encodeAssetLibrary({'IR/1': original});
    final tampered = Uint8List.fromList(
      utf8.encode(utf8.decode(encoded).replaceFirst('Cab.wav', 'Fake.wav')),
    );
    expect(() => decodeAssetLibrary(tampered), throwsFormatException);
    expect(
      () => encodeAssetLibrary({'Clone/2': original}),
      throwsFormatException,
    );
    expect(
      () => encodeAssetLibrary({'IR/11': original}),
      throwsFormatException,
    );
  });
}
