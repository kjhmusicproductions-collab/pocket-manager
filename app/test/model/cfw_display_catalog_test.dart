import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/cfw_display_catalog.dart';
import 'package:sonicmaster/protocol/selected_effects_decoder.dart';

import '../support/test_assets.dart';

void main() {
  test(
    'CFW display metadata never adds stock write commands or parameters',
    () {
      final stock = loadTestDataAssets();
      final cfw = withCfwDisplayCatalog(stock);
      expect(stock.effects.byId(717), isNull);
      expect(cfw.effects.byId(717)!.name, 'Float');
      expect(cfw.effects.byId(426)!.name, 'User IR 10');
      expect(cfw.effects.byId(910)!.name, 'User Profile 10');
      expect(cfw.effects.byId(717)!.params, isEmpty);
      expect(identical(cfw.commands, stock.commands), isTrue);
      expect(identical(cfw.parameters, stock.parameters), isTrue);
    },
  );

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
