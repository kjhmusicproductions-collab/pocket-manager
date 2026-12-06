import 'dart:typed_data';

import '../model/cfw_studio_models.dart';
import 'cfw_live_frames.dart';
import 'cfw_preset_data.dart';
import 'sysex_write_frame.dart';

/// Rebinds the verified common Delay parameter slots to Studio Delay. CFW
/// associates both Scene masks with one model and drops stale knob values on Save.
class CfwDelaySceneMigration {
  CfwDelaySceneMigration._(
    this.source,
    this.scenes,
    this.baseLevels,
    this.baseOn,
  );

  factory CfwDelaySceneMigration.prepare(
    CfwPresetScenes scenes,
    CfwPresetData base,
  ) {
    final entry = scenes.modules[module]!;
    final source = base.modelAt(module);
    if (!_compatibleSources.contains(source)) {
      throw StateError(
        'This Delay model has no verified Mix/Feedback mapping.',
      );
    }
    final sourceEntry = ByteData.sublistView(entry);
    if ((entry[1] & 0xe1) != 1 ||
        sourceEntry.getUint32(4, Endian.little) != source) {
      throw StateError(
        'The Scene values are not bound to the current Delay model.',
      );
    }
    if (((entry[2] | entry[3]) & ~0x05) != 0) {
      throw StateError(
        'These Scenes also change other Delay controls. Only Mix and Feedback can move to Studio Delay.',
      );
    }
    final levels = {
      for (final slot in _commonSlots)
        slot: _percent(base.parameterAt(module, slot)),
    };
    final migrated = Uint8List.fromList(entry);
    ByteData.sublistView(
      migrated,
    ).setUint32(4, cfwStudioDelayWireId, Endian.little);
    final plan = CfwDelaySceneMigration._(
      source,
      scenes.replaceModule(migrated),
      levels,
      base.moduleIsOn(module),
    );
    plan._verifyOverrides(base);
    return plan;
  }

  static const module = 7;
  static const _commonSlots = [0, 2]; // Mix, Feedback
  static const _compatibleSources = {
    // Stock and the compatible legacy delays in the Pocket Master catalog.
    0x0b000000, 0x0b000001, 0x0b000002, 0x0b000004, 0x0b000005,
    0x0b000006, 0x0b000008, 0x0b00000b, 0x0b00000c, 0x0b00000d,
    0x0b00000e, 0x0b000010, 0x0b000011, 0x0b000012, 0x0b000013,
    0x0b000014, 0x0b000018, 0x0b000035,
    // Native Tape Echo, Dual, Shimmer, Swell and Lo-Fi Delay.
    0x0b0000c1, 0x0b0000c2, 0x0b0000c3, 0x0b0000c4, 0x0b0000c5,
  };

  final int source;
  final CfwPresetScenes scenes;
  final Map<int, int> baseLevels;
  final bool baseOn;

  Iterable<String> get baseWrites => baseLevels.entries.map(
    (entry) => buildCfwParameterFrame(module, entry.key, entry.value),
  );

  String get sceneWrite {
    final entry = scenes.modules[module]!;
    // CFW binds this edit-buffer write to the current model. The readback's
    // four-byte model ID is not part of the write payload.
    return buildSysexWriteFrame([
      0x11,
      0x33,
      module,
      entry[1],
      entry[2],
      entry[3],
      ...entry.skip(8),
    ]);
  }

  void verifyBase(CfwPresetData base) {
    if (base.modelAt(module) != cfwStudioDelayWireId ||
        base.moduleIsOn(module) != baseOn ||
        baseLevels.entries.any(
          (level) => base.parameterAt(module, level.key) != level.value,
        )) {
      throw StateError(
        'Studio Delay Base values did not match the pedal readback.',
      );
    }
  }

  void verifyBeforeSave(CfwPresetData live, CfwPresetData stored) {
    if (stored.modelAt(module) != source ||
        live.modelAt(module) != cfwStudioDelayWireId) {
      throw StateError(
        'The original or current Delay model changed. Reload before saving.',
      );
    }
    _verifyOverrides(live);
  }

  void _verifyOverrides(CfwPresetData base) {
    final entry = scenes.modules[module]!;
    final data = ByteData.sublistView(entry);
    var offset = 8;
    for (var scene = 1; scene <= 2; scene++) {
      final mask = entry[scene + 1];
      final flags = entry[1] >> (scene == 1 ? 1 : 3);
      if ((flags & 1) != 0 && ((flags & 2) != 0) == base.moduleIsOn(module)) {
        throw StateError(
          'Scene $scene has a Delay switch that CFW would drop because it matches Base.',
        );
      }
      for (final slot in _commonSlots) {
        if ((mask & (1 << slot)) == 0) continue;
        final override = _percent(data.getFloat32(offset, Endian.little));
        offset += 4;
        if (override == base.parameterAt(module, slot)) {
          throw StateError(
            'Scene $scene has a Delay value that CFW would drop because it matches Base.',
          );
        }
      }
    }
  }

  static int _percent(double value) {
    if (!value.isFinite ||
        value < 0 ||
        value > 100 ||
        value != value.truncate()) {
      throw const FormatException(
        'Delay Mix/Feedback must use whole percentages from 0 to 100.',
      );
    }
    return value.toInt();
  }
}
