import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 排序鍵值後雜湊，避免 JSON key 次序造成不同；checksum 只檢查損壞，不是來源認證。
String presetChecksum(Object? value) {
  Object? canonical(Object? v) {
    if (v is Map) {
      final keys = v.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: canonical(v[key])};
    }
    if (v is List) return v.map(canonical).toList();
    return v;
  }

  return sha256.convert(utf8.encode(jsonEncode(canonical(value)))).toString();
}

class PresetArchive {
  PresetArchive({
    required this.deviceModel,
    required Map<int, Map<String, dynamic>> slots,
  }) : slots = {
         for (final e in slots.entries)
           e.key: jsonDecode(jsonEncode(e.value)) as Map<String, dynamic>,
       } {
    if (slots.isEmpty || slots.keys.any((n) => n < 1 || n > 50)) {
      throw const FormatException('Expected User slots 1–50');
    }
  }
  final String deviceModel;
  final Map<int, Map<String, dynamic>> slots;
  Map<String, dynamic> toJson() {
    final payload = <String, dynamic>{
      'format': 'tonedock-slot-backup',
      'version': 1,
      'sourceDevice': deviceModel,
      'scope': 'user-presets-only',
      'customAssetAudioIncluded': false,
      'slots': {for (final e in slots.entries) e.key.toString(): e.value},
    };
    return {...payload, 'checksum': presetChecksum(payload)};
  }

  factory PresetArchive.fromJson(Map<String, dynamic> doc) {
    if (doc['format'] != 'tonedock-slot-backup' || doc['version'] != 1) {
      throw const FormatException('Unsupported backup format');
    }
    final payload = Map<String, dynamic>.from(doc)..remove('checksum');
    if (doc['checksum'] != presetChecksum(payload)) {
      throw const FormatException('Backup checksum mismatch');
    }
    final raw = doc['slots'];
    if (raw is! Map || raw.isEmpty) {
      throw const FormatException('Backup has no slots');
    }
    final slots = <int, Map<String, dynamic>>{};
    for (final e in raw.entries) {
      final slot = int.tryParse(e.key.toString());
      if (slot == null ||
          slot.toString() != e.key ||
          slot < 1 ||
          slot > 50 ||
          e.value is! Map) {
        throw const FormatException('Invalid backup slot');
      }
      slots[slot] = (e.value as Map).cast<String, dynamic>();
    }
    return PresetArchive(
      deviceModel: doc['sourceDevice'] as String,
      slots: slots,
    );
  }
}
