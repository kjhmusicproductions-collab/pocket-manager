import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'preset_archive.dart';

class BundleAsset {
  BundleAsset({required this.name, required Uint8List bytes, this.effectId})
    : _bytes = Uint8List.fromList(bytes) {
    if (name.isEmpty ||
        name.length > 160 ||
        name.contains(RegExp(r'[/\\\x00-\x1f]')) ||
        !RegExp(r'\.(wav|nam|clo)$', caseSensitive: false).hasMatch(name) ||
        bytes.isEmpty ||
        bytes.length > 16 * 1024 * 1024 ||
        (effectId != null &&
            !((effectId! >= 416 && effectId! <= 420) ||
                (effectId! >= 901 && effectId! <= 905)))) {
      throw const FormatException(
        'Invalid original IR/NAM file, mapping or size (maximum 16 MB per file)',
      );
    }
    if (effectId != null &&
        (effectId! < 901
            ? !name.toLowerCase().endsWith('.wav')
            : !RegExp(r'\.(nam|clo)$', caseSensitive: false).hasMatch(name))) {
      throw const FormatException(
        'Match WAV files to IR slots and NAM/CLO files to User Profiles',
      );
    }
  }
  final String name;
  final int? effectId;
  final Uint8List _bytes;
  Uint8List get bytes => Uint8List.fromList(_bytes);
  int get byteLength => _bytes.length;
  Map<String, dynamic> toJson() => {
    'name': name,
    'effectId': effectId,
    'data': base64Encode(_bytes),
    'sha256': sha256.convert(_bytes).toString(),
  };
  factory BundleAsset.fromJson(Map<String, dynamic> doc) {
    final encoded = doc['data'] as String;
    if (encoded.length > 23 * 1024 * 1024) {
      throw const FormatException('Original file is too large');
    }
    final asset = BundleAsset(
      name: doc['name'] as String,
      effectId: doc['effectId'] as int?,
      bytes: base64Decode(encoded),
    );
    if (asset.toJson()['sha256'] != doc['sha256']) {
      throw const FormatException('Original file checksum differs');
    }
    return asset;
  }
}

/// One portable file. Original audio comes from user-supplied files, never
/// from an invented hardware read or from preset parameter values.
class PresetBundle {
  PresetBundle(this.presets, List<BundleAsset> originals)
    : assets = List.unmodifiable(originals) {
    final mapped = assets.map((a) => a.effectId).whereType<int>().toList();
    if (assets.length > 32 ||
        mapped.toSet().length != mapped.length ||
        assets.fold<int>(0, (n, a) => n + a._bytes.length) > 64 * 1024 * 1024) {
      throw const FormatException(
        'Duplicate asset mappings or backup exceeds 64 MB of originals',
      );
    }
  }
  final PresetArchive presets;
  final List<BundleAsset> assets;
  Set<int> get missingReferencedAssets => {
    for (final doc in presets.slots.values)
      for (final raw in (doc['externalAssets'] as List?) ?? const [])
        if (!assets.any((a) => a.effectId == raw['effectId']))
          raw['effectId'] as int,
  };
  Map<String, dynamic> _payload() => {
    'format': 'pocket-manager-bundle',
    'version': 1,
    'presets': presets.toJson(),
    'originalFiles': assets.map((a) => a.toJson()).toList(),
    'hardwareAssetAudioRead': false,
    'missingOriginalSlots': missingReferencedAssets.toList()..sort(),
  };
  Map<String, dynamic> toJson() {
    final payload = _payload();
    return {...payload, 'checksum': presetChecksum(payload)};
  }

  factory PresetBundle.fromJson(Map<String, dynamic> doc) {
    if (doc['format'] != 'pocket-manager-bundle' ||
        doc['version'] != 1 ||
        doc['hardwareAssetAudioRead'] != false) {
      throw const FormatException('Unsupported backup bundle');
    }
    final files = doc['originalFiles'] as List;
    if (files.length > 32) {
      throw const FormatException('Too many original files');
    }
    final result = PresetBundle(
      PresetArchive.fromJson((doc['presets'] as Map).cast<String, dynamic>()),
      files
          .map((a) => BundleAsset.fromJson((a as Map).cast<String, dynamic>()))
          .toList(),
    );
    if (result.toJson()['checksum'] != doc['checksum']) {
      throw const FormatException('Backup bundle checksum differs');
    }
    return result;
  }
}
