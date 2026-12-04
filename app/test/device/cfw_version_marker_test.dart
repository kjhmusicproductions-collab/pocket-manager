import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/cfw_version_marker.dart';

void main() {
  test('recognizes explicit CFW 1.1.5 text in a reply', () {
    expect(cfwVersionMarker('56312E332E332D434657312E312E35'), '1.1.5');
  });

  test('recognizes explicit text encoded as transport nibbles', () {
    final bytes = 'CFW1.1.5'.codeUnits;
    final nibbleEncoded = bytes
        .expand((byte) => [byte >> 4, byte & 0x0f])
        .map((nibble) => nibble.toRadixString(16).padLeft(2, '0'))
        .join();
    expect(cfwVersionMarker(nibbleEncoded), '1.1.5');
  });

  test('stock base version and a partial CFW token do not identify CFW', () {
    expect(cfwVersionMarker('56312E332E33'), isNull);
    expect(cfwVersionMarker('434657'), isNull);
    expect(cfwVersionMarker(''), isNull);
  });
}
