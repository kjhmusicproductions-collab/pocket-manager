import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/clone_capture.dart';
import 'package:sonicmaster/model/preset_bundle.dart';

void main() {
  test(
    'uses explicit capture metadata and avoids inferring from a slot name',
    () {
      for (final (gearType, expected) in const [
        ('amp_cab', CloneCapture.fullRig),
        ('amp_pedal_cab', CloneCapture.fullRig),
        ('Full-Rig', CloneCapture.fullRig),
        ('amp', CloneCapture.amp),
        ('preamp', CloneCapture.amp),
        ('pedal', CloneCapture.pedal),
        ('pedal_amp', CloneCapture.pedalAmp),
        ('studio', CloneCapture.unknown),
        ('some amp/cab', CloneCapture.unknown),
        (null, CloneCapture.unknown),
      ]) {
        final bytes = utf8.encode(
          jsonEncode({
            'metadata': {'gear_type': gearType},
          }),
        );
        expect(
          CloneCapture.fromAsset(BundleAsset(name: 'Pack.NAM', bytes: bytes)),
          expected,
        );
        expect(
          CloneCapture.fromAsset(
            BundleAsset(name: 'Full Rig.clo', bytes: bytes),
          ),
          CloneCapture.unknown,
        );
      }
      final corrupt = BundleAsset(
        name: 'amp.nam',
        bytes: Uint8List.fromList([255]),
      );
      expect(CloneCapture.fromAsset(corrupt), CloneCapture.unknown);
    },
  );
}
