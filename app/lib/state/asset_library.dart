import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model/preset_archive.dart';
import '../model/preset_bundle.dart';

const assetLibraryFileLimit = 64 * 1024 * 1024;
final assetLibraryProvider = StateProvider<Map<String, BundleAsset>>(
  (_) => const {},
);

String assetSlotKey(String bank, int slot) => '$bank/$slot';

void validateAssetLibrary(Map<String, BundleAsset> slots) {
  var size = 0;
  for (final MapEntry(:key, :value) in slots.entries) {
    if (!RegExp(r'^(IR|Clone)/([1-9]|10)$').hasMatch(key) ||
        key.startsWith('IR/') != value.name.toLowerCase().endsWith('.wav') ||
        value.effectId != null) {
      throw const FormatException('Original file does not match its slot');
    }
    size += value.byteLength;
  }
  if (size > assetLibraryFileLimit) {
    throw const FormatException('Library exceeds 64 MB');
  }
}

Uint8List encodeAssetLibrary(Map<String, BundleAsset> slots) {
  validateAssetLibrary(slots);
  final doc = {
    'format': 'pocket-manager-assets',
    'version': 1,
    'originals': slots.map((key, value) => MapEntry(key, value.toJson())),
  };
  final encoded = Uint8List.fromList(
    utf8.encode(jsonEncode({...doc, 'checksum': presetChecksum(doc)})),
  );
  decodeAssetLibrary(encoded);
  return encoded;
}

Map<String, BundleAsset> decodeAssetLibrary(Uint8List bytes) {
  if (bytes.length > 90 * 1024 * 1024) {
    throw const FormatException('Library file is too large');
  }
  final doc = (jsonDecode(utf8.decode(bytes)) as Map).cast<String, dynamic>();
  final checksum = doc.remove('checksum');
  if (doc['format'] != 'pocket-manager-assets' ||
      doc['version'] != 1 ||
      checksum != presetChecksum(doc)) {
    throw const FormatException('Invalid asset library or checksum');
  }
  final originals = (doc['originals'] as Map).cast<String, dynamic>();
  if (originals.length > 20) {
    throw const FormatException('Library has too many slots');
  }
  final slots = originals.map(
    (key, value) => MapEntry(
      key,
      BundleAsset.fromJson((value as Map).cast<String, dynamic>()),
    ),
  );
  validateAssetLibrary(slots);
  return Map.unmodifiable(slots);
}
