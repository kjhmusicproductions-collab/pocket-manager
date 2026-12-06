import '../protocol/cfw_asset_frames.dart';

/// Firmware identity from the CFW settings protocol, register 12 2A v1.
String? cfwVersionFromCapabilities(String replyHex) {
  final payload = CfwAssetFrames.payload(replyHex);
  if (payload == null ||
      payload.length < 25 ||
      payload[0] != 0x12 ||
      payload[1] != 0x2a ||
      payload[2] != 1 ||
      payload.length < 25 + 2 * payload[24]) {
    return null;
  }
  final tag = String.fromCharCodes(
    payload.sublist(3, 19).takeWhile((byte) => byte != 0),
  ).trim();
  return RegExp(
    r'^(?:v?\d+\.\d+\.\d+[- ]+CFW[ -]*|CFW[ -]*)?'
    r'v?(\d+\.\d+(?:\.\d+)?)$',
    caseSensitive: false,
  ).firstMatch(tag)?.group(1);
}

/// Recognizes only an explicit CFW version string in a device reply. The
/// stock base version (V1.3.3) and the shared BLE name cannot establish CFW.
/// The transport can deliver either ordinary bytes or nibble-encoded bytes.
String? cfwVersionMarker(String replyHex) {
  final compact = replyHex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
  if (compact.length.isOdd) return null;

  String? findIn(String hex) {
    final bytes = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    final text = String.fromCharCodes(bytes);
    return RegExp(
      r'CFW[ -]?(\d+\.\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(text)?.group(1);
  }

  final direct = findIn(compact);
  if (direct != null) return direct;

  final wire = <int>[];
  for (var i = 0; i + 1 < compact.length; i += 2) {
    wire.add(int.parse(compact.substring(i, i + 2), radix: 16));
  }
  // A packed nibble stream contains one 0..15 byte per source nibble.
  for (var start = 0; start <= wire.length - 6; start++) {
    if (wire[start] != 4 ||
        wire[start + 1] != 3 ||
        wire[start + 2] != 4 ||
        wire[start + 3] != 6 ||
        wire[start + 4] != 5 ||
        wire[start + 5] != 7) {
      continue;
    }
    final decoded = StringBuffer();
    for (
      var i = start;
      i + 1 < wire.length && wire[i] < 16 && wire[i + 1] < 16;
      i += 2
    ) {
      decoded.writeCharCode(wire[i] * 16 + wire[i + 1]);
    }
    final match = RegExp(
      r'^CFW[ -]?(\d+\.\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(decoded.toString());
    if (match != null) return match.group(1);
  }
  return null;
}
