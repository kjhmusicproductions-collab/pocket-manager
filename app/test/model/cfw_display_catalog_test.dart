import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/cfw_display_catalog.dart';
import 'package:sonicmaster/protocol/cfw_live_frames.dart';
import 'package:sonicmaster/protocol/selected_effects_decoder.dart';

import '../support/test_assets.dart';

void main() {
  test('CFW published effect schemas retain the stock command library', () {
    final stock = loadTestDataAssets();
    final cfw = withCfwDisplayCatalog(stock);
    expect(stock.effects.byId(717), isNull);
    expect(cfw.effects.byId(717)!.name, 'Float');
    expect(cfw.effects.byId(426)!.name, 'User IR 10');
    expect(cfw.effects.byId(910)!.name, 'User Profile 10');
    for (final id in const [717, 718]) {
      expect(cfw.effects.byId(id)!.params, stock.effects.byId(701)!.params);
    }
    for (var id = 422; id <= 428; id++) {
      expect(cfw.effects.byId(id)!.params, stock.effects.byId(401)!.params);
    }
    for (var id = 906; id <= 910; id++) {
      expect(cfw.effects.byId(id)!.params, stock.effects.byId(901)!.params);
    }
    expect(identical(cfw.commands, stock.commands), isTrue);
    expect(identical(cfw.parameters, stock.parameters), isTrue);
  });

  test('Pocket Master CFW additions all have a model and select frame', () {
    final data = withCfwDisplayCatalog(loadTestDataAssets());
    for (final entry in cfw115SmartBoxEffects.entries) {
      for (final id in entry.value) {
        expect(data.effects.byId(id), isNotNull);
        expect(
          data.commands.effectType(entry.key, id) ??
              cfw115EffectFrames[entry.key]?[id],
          isNotNull,
        );
      }
    }
  });

  test('a CFW reply identifies Float and the tenth media slots', () {
    final stock = loadTestDataAssets();
    final cfw = withCfwDisplayCatalog(stock);
    final chars = List.filled(900, '0');
    for (final (module, signature) in const [
      (7, '0101'),
      (4, '070009000001'),
      (9, '09'),
    ]) {
      // SelectedEffectsDecoder prepends its 22-char USB packet header.
      final offset = 422 + 2 * cfw.signatures.byModule[module]!.offset - 22;
      for (var i = 0; i < signature.length; i++) {
        chars[offset + i] = signature[i];
      }
    }
    final decoded = SelectedEffectsDecoder(cfw.signatures).decode(chars.join());
    expect(decoded[7], 717);
    expect(decoded[4], 426);
    expect(decoded[9], 910);
    final original = SelectedEffectsDecoder(
      stock.signatures,
    ).decode(chars.join());
    expect(original[7], isNull);
    expect(original[4], isNull);
    expect(original[9], isNull);
  });
}
