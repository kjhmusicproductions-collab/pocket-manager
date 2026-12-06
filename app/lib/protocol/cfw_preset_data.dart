import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;

import 'cfw_asset_frames.dart';
import 'crc16_modbus.dart';
import 'sysex_chunk_upload.dart';

enum CfwPresetRead {
  record(0x4f),
  storedScenes(0x34),
  liveScenes(0x33);

  const CfwPresetRead(this.command);
  final int command;

  String request(int slot) {
    RangeError.checkValueInInterval(slot, 1, 50, 'slot');
    return SysexChunkUpload.frame(1, 0, [
      0x12,
      command,
      if (this != liveScenes) slot - 1,
      if (this == record) ...[0, 0, 0],
    ]);
  }

  Uint8List? reply(String hex, int slot) {
    final bytes = CfwAssetFrames.payload(hex);
    final offset = this == storedScenes ? 3 : 2;
    if (bytes == null ||
        bytes.length < offset ||
        bytes[0] != 0x12 ||
        bytes[1] != command ||
        (this == storedScenes && bytes[2] != slot - 1)) {
      return null;
    }
    return Uint8List.sublistView(bytes, offset);
  }
}

/// The base data shared by live 12 41 and non-selecting flash read 12 4F.
/// Opaque parameter bytes preserve values the stock UI does not decode.
class CfwPresetData {
  CfwPresetData._(this.name, this.fields, this.stomp);

  factory CfwPresetData.fromFlash(Uint8List bytes) {
    if (bytes.length != 494 ||
        ByteData.sublistView(bytes).getUint32(0, Endian.little) != 0xffffffff) {
      throw const FormatException('Invalid CFW preset record');
    }
    final name = String.fromCharCodes(
      bytes.sublist(4, 20).takeWhile((byte) => byte != 0),
    );
    return _parse(bytes, 20, name);
  }

  factory CfwPresetData.fromLive(String hex) {
    final bytes = CfwAssetFrames.payload(hex);
    if (bytes == null ||
        bytes.length < 24 ||
        bytes[0] != 0x12 ||
        bytes[1] != 0x41) {
      throw const FormatException('Incomplete live preset');
    }
    return _parse(bytes, 2, null);
  }

  static CfwPresetData _parse(Uint8List bytes, int start, String? name) {
    final data = ByteData.sublistView(bytes);
    final fields = <int, Uint8List>{};
    Uint8List? stomp;
    var offset = start;
    while (offset + 4 <= bytes.length) {
      final group = data.getUint16(offset, Endian.little);
      final end = offset + 4 + data.getUint16(offset + 2, Endian.little);
      offset += 4;
      if (end > bytes.length) break;
      if (group == 3) {
        stomp = Uint8List.sublistView(bytes, offset, end);
      } else {
        while (offset + 4 <= end) {
          final tag = data.getUint16(offset, Endian.little);
          final next = offset + 4 + data.getUint16(offset + 2, Endian.little);
          offset += 4;
          if (next > end) {
            throw const FormatException('Incomplete CFW preset field');
          }
          fields[tag] = Uint8List.sublistView(bytes, offset, next);
          offset = next;
        }
        if (offset != end) {
          throw const FormatException('Incomplete CFW preset group');
        }
      }
      offset = end;
    }
    const sizes = {
      0x2001: 4,
      0x2002: 4,
      0x3001: 4,
      0x3002: 10,
      0x3003: 40,
      0x3004: 320,
    };
    if (offset != bytes.length ||
        stomp == null ||
        stomp.length != 8 ||
        sizes.entries.any(
          (field) => fields[field.key]?.length != field.value,
        )) {
      throw const FormatException('Incomplete CFW preset data');
    }
    return CfwPresetData._(name, fields, stomp);
  }

  final String? name;
  final Map<int, Uint8List> fields;
  final Uint8List stomp;

  int modelAt(int module) => ByteData.sublistView(
    fields[0x3003]!,
  ).getUint32(module * 4, Endian.little);

  bool moduleIsOn(int module) {
    final bit = module == 9 ? 3 : module;
    final states = ByteData.sublistView(
      fields[0x3001]!,
    ).getUint32(0, Endian.little);
    return (states & (1 << bit)) != 0;
  }

  /// Eight float32 slots per module in TLV 3004.
  double parameterAt(int module, int parameter) => ByteData.sublistView(
    fields[0x3004]!,
  ).getFloat32((module * 8 + parameter) * 4, Endian.little);

  String? difference(CfwPresetData other) {
    const labels = {
      0x2001: 'preset volume',
      0x2002: 'BPM',
      0x3001: 'module states',
      0x3002: 'signal chain',
      0x3003: 'effect models',
      0x3004: 'parameter values',
    };
    for (final entry in labels.entries) {
      if (!listEquals(fields[entry.key], other.fields[entry.key])) {
        return entry.value;
      }
    }
    return listEquals(stomp, other.stomp) ? null : 'Stomp assignments';
  }
}

/// Scene sections use a CRC-protected SC header with one variable entry
/// per module. The encoded entries compare losslessly, independent of order.
class CfwPresetScenes {
  CfwPresetScenes._(this.raw, this.modules);

  static const _maxSize = 616;

  factory CfwPresetScenes.decode(Uint8List bytes) {
    const invalid = FormatException('Incomplete or invalid CFW scene data');
    if (bytes.length < 8) throw invalid;
    final data = ByteData.sublistView(bytes);
    final length = data.getUint16(4, Endian.little);
    final body = bytes[2];
    if (data.getUint16(0, Endian.little) != 0x4353 ||
        (body != 1 && body != 2) ||
        length < 8 ||
        length > _maxSize ||
        length > bytes.length ||
        data.getUint16(6, Endian.little) !=
            Crc16Modbus.ofBytes(bytes.sublist(8, length))) {
      throw invalid;
    }
    final entries = <int, Uint8List>{};
    var offset = 8;
    int countBits(int value) => [
      for (var bit = 0; bit < 8; bit++)
        if ((value & (1 << bit)) != 0) bit,
    ].length;
    for (var i = 0; i < bytes[3]; i++) {
      if (offset + 8 > length) throw invalid;
      final module = bytes[offset];
      final end =
          offset +
          8 +
          4 * (countBits(bytes[offset + 2]) + countBits(bytes[offset + 3]));
      if (module >= 10 || entries.containsKey(module) || end > length) {
        throw invalid;
      }
      entries[module] = Uint8List.sublistView(bytes, offset, end);
      offset = end;
    }
    if (offset != length) throw invalid;
    return CfwPresetScenes._(Uint8List.sublistView(bytes, 0, length), entries);
  }

  final Uint8List raw;
  final Map<int, Uint8List> modules;

  static const _onOff = 0x0a;
  static const _stale = 0x80;

  static bool _switchOnly(Uint8List entry) =>
      (entry[1] & _onOff) != 0 &&
      (entry[1] & 0x60) == 0 &&
      entry[2] == 0 &&
      entry[3] == 0;

  bool get hasOnOff => modules.values.any((entry) => (entry[1] & _onOff) != 0);

  /// CFW 1.1.5 can return an empty flash scene read for presets with on/off
  /// overrides. The live edit-buffer read is authoritative for that case.
  bool matchesStored(CfwPresetScenes stored) =>
      sameSettingsAs(stored) || (stored.modules.isEmpty && hasOnOff);

  /// The effect ID and stale bit bind Scene knob values to their model. An
  /// on/off-only entry switches the block even when those fields differ.
  bool sameSettingsAs(CfwPresetScenes other) =>
      modules.length == other.modules.length &&
      modules.entries.every((entry) {
        final before = entry.value;
        final after = other.modules[entry.key];
        return listEquals(before, after) ||
            (after != null &&
                _switchOnly(before) &&
                _switchOnly(after) &&
                ((before[1] ^ after[1]) & ~_stale) == 0);
      });

  bool hasParameterOverrides(int module) {
    final entry = modules[module];
    return entry != null && (entry[2] | entry[3]) != 0;
  }

  CfwPresetScenes replaceModule(Uint8List entry) {
    final previous = modules[entry[0]];
    if (previous == null) throw const FormatException('Scene entry is missing');
    final offset = previous.offsetInBytes - raw.offsetInBytes;
    final updated = Uint8List.fromList([
      ...raw.take(offset),
      ...entry,
      ...raw.skip(offset + previous.length),
    ]);
    if (updated.length > _maxSize) {
      throw const FormatException(
        'The pedal has no room to retain these Delay Scene values.',
      );
    }
    ByteData.sublistView(updated)
      ..setUint16(4, updated.length, Endian.little)
      ..setUint16(6, Crc16Modbus.ofBytes(updated.sublist(8)), Endian.little);
    return CfwPresetScenes.decode(updated);
  }

  void ensureModelCanChange(int module) {
    final entry = modules[module];
    if (entry == null || _switchOnly(entry)) return;
    final scenes = [
      if (entry[2] != 0) 'Scene 1',
      if (entry[3] != 0) 'Scene 2',
    ].join(' and ');
    throw StateError(
      scenes.isEmpty
          ? 'This block has Scene editing enabled. Keep its model to preserve that setting.'
          : 'Changing this model would remove the knob settings in $scenes. '
                'CFW shares one model across Base and both Scenes.',
    );
  }

  void ensureCanSave(
    CfwPresetData live,
    CfwPresetData stored, {
    int? verifiedMigratedModule,
  }) {
    for (final entry in modules.entries) {
      final values = entry.value;
      final modelChanged = live.modelAt(entry.key) != stored.modelAt(entry.key);
      final stale = (values[1] & _stale) != 0;
      if (_switchOnly(values)) {
        // The firmware can discard a Scene switch that duplicates Base on
        // save. Preserve explicit overrides when changing a model.
        if (modelChanged || stale) {
          final baseOn = live.moduleIsOn(entry.key);
          final flags = values[1];
          final redundantScene1 =
              (flags & 2) != 0 && ((flags & 4) != 0) == baseOn;
          final redundantScene2 =
              (flags & 8) != 0 && ((flags & 16) != 0) == baseOn;
          if (redundantScene1 || redundantScene2) {
            throw StateError(
              'CFW would drop a Scene switch that now matches Base. '
              'Keep the original model to preserve both Scene settings.',
            );
          }
        }
        continue;
      }
      final hasParameters = (values[2] | values[3]) != 0;
      if (stale ||
          (hasParameters &&
              modelChanged &&
              entry.key != verifiedMigratedModule)) {
        throw StateError(
          'An effect model changed under existing Scenes. Restore its original model before saving.',
        );
      }
    }
  }
}
