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
    this.baseParameters,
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
        'This Delay model has no verified Scene parameter mapping.',
      );
    }
    final sourceEntry = ByteData.sublistView(entry);
    if ((entry[1] & 0xe1) != 1 ||
        sourceEntry.getUint32(4, Endian.little) != source) {
      throw StateError(
        'The Scene values are not bound to the current Delay model.',
      );
    }
    // Slap has no Sync, Sweep has separate sweep and delay Sync, and
    // native CFW delays pack Delay Sync and Trail together.
    final sourceModeSlot = switch (source) {
      0x0b000005 => null,
      0x0b000006 => 6,
      >= 0x0b0000c1 => _modeSlot,
      _ => 3,
    };
    final combinedMode = sourceModeSlot == _modeSlot;
    final allowed = 0x07 | (sourceModeSlot == null ? 0 : 1 << sourceModeSlot);
    if (((entry[2] | entry[3]) & ~allowed) != 0) {
      throw StateError(
        'These Scenes also change other Delay controls. Only Mix, Feedback, Time and Delay Sync can move to Studio Delay.',
      );
    }
    final sourceMode = sourceModeSlot == null
        ? 0
        : base.parameterAt(module, sourceModeSlot);
    final baseMode = _studioMode(sourceMode, combinedMode);
    final sourceTime = base.parameterAt(module, _timeSlot);
    final baseTime = _migratedTime(sourceTime, baseMode, 'Base', source);
    // Mode goes first, as changing Sync can reset the Time on the pedal.
    final parameters = {
      _modeSlot: baseMode,
      _timeSlot: baseTime,
      _mixSlot: _percent(base.parameterAt(module, _mixSlot)),
      _feedbackSlot: _percent(base.parameterAt(module, _feedbackSlot)),
    };
    final sourceScenes = _sceneValues(entry);
    final targetScenes = <Map<int, int>>[];
    for (final (index, values) in sourceScenes.indexed) {
      final modeOverride = sourceModeSlot == null
          ? null
          : values[sourceModeSlot];
      final mode = modeOverride == null
          ? baseMode
          : _studioMode(modeOverride, combinedMode);
      final time = _migratedTime(
        values[_timeSlot] ?? sourceTime,
        mode,
        'Scene ${index + 1}',
        source,
      );
      targetScenes.add({
        if (values[_mixSlot] case final value?) _mixSlot: _percent(value),
        if (values.containsKey(_timeSlot) || time != baseTime) _timeSlot: time,
        if (values[_feedbackSlot] case final value?)
          _feedbackSlot: _percent(value),
        if (modeOverride != null) _modeSlot: mode,
      });
    }
    final plan = CfwDelaySceneMigration._(
      source,
      scenes.replaceModule(_encodeScenes(entry[1], targetScenes)),
      parameters,
      base.moduleIsOn(module),
    );
    plan._verifyOverrides(parameters, plan.baseOn);
    return plan;
  }

  static const module = 7;
  static const _mixSlot = 0;
  static const _timeSlot = 1;
  static const _feedbackSlot = 2;
  static const _modeSlot = 7;
  static const _syncMask = 2;
  static final _timeParameter = cfwStudioModels[751]!.definition.params
      .singleWhere((parameter) => parameter.algId == _timeSlot);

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
  final Map<int, int> baseParameters;
  final bool baseOn;

  Iterable<String> get baseWrites => baseParameters.entries.map(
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
        baseParameters.entries.any(
          (parameter) =>
              base.parameterAt(module, parameter.key) != parameter.value,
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
    _verifyOverrides({
      for (final slot in baseParameters.keys)
        slot: live.parameterAt(module, slot),
    }, live.moduleIsOn(module));
  }

  void _verifyOverrides(Map<int, num> base, bool baseIsOn) {
    final entry = scenes.modules[module]!;
    final baseMode = _studioMode(base[_modeSlot]!, true);
    final baseTime = _requireTime(base[_timeSlot]!, baseMode, 'Base');
    for (final (index, values) in _sceneValues(entry).indexed) {
      final scene = index + 1;
      final flags = entry[1] >> (index == 0 ? 1 : 3);
      if ((flags & 1) != 0 && ((flags & 2) != 0) == baseIsOn) {
        throw StateError(
          'Scene $scene has a Delay switch that CFW would drop because it matches Base.',
        );
      }
      final mode = _studioMode(values[_modeSlot] ?? baseMode, true);
      _requireTime(values[_timeSlot] ?? baseTime, mode, 'Scene $scene');
      if (values.entries.any((value) => base[value.key] == value.value)) {
        throw StateError(
          'Scene $scene has a Delay value that CFW would drop because it matches Base.',
        );
      }
    }
  }

  static List<Map<int, double>> _sceneValues(Uint8List entry) {
    final data = ByteData.sublistView(entry);
    final scenes = <Map<int, double>>[];
    var offset = 8;
    for (final mask in [entry[2], entry[3]]) {
      final values = <int, double>{};
      for (var slot = 0; slot < 8; slot++) {
        if ((mask & (1 << slot)) == 0) continue;
        values[slot] = data.getFloat32(offset, Endian.little);
        offset += 4;
      }
      scenes.add(values);
    }
    return scenes;
  }

  static Uint8List _encodeScenes(int flags, List<Map<int, int>> scenes) {
    final count = scenes[0].length + scenes[1].length;
    final data = ByteData(8 + count * 4)
      ..setUint8(0, module)
      ..setUint8(1, flags)
      ..setUint32(4, cfwStudioDelayWireId, Endian.little);
    var offset = 8;
    for (final (index, scene) in scenes.indexed) {
      var mask = 0;
      // Values in each Scene section are ordered by the set bits in its mask.
      for (final slot in [_mixSlot, _timeSlot, _feedbackSlot, _modeSlot]) {
        final value = scene[slot];
        if (value == null) continue;
        mask |= 1 << slot;
        data.setFloat32(offset, value.toDouble(), Endian.little);
        offset += 4;
      }
      data.setUint8(index + 2, mask);
    }
    return data.buffer.asUint8List();
  }

  static int _studioMode(num value, bool combined) {
    if (!value.isFinite ||
        value < 0 ||
        value > (combined ? 3 : 1) ||
        value != value.truncate()) {
      throw const FormatException(
        'The preset contains an invalid Delay Sync value.',
      );
    }
    return combined ? value.toInt() : value.toInt() * _syncMask;
  }

  static int _migratedTime(
    double value,
    int mode,
    String location,
    int source,
  ) {
    // When Sync is enabled physically on a native delay, CFW can leave a
    // valid millisecond value in the Time slot until a note is chosen. It
    // plays a quarter note in that state. Store the effective note explicitly.
    final sourceMax = source == 0x0b0000c5 ? 2000 : 1000;
    if (source >= 0x0b0000c1 &&
        (mode & _syncMask) != 0 &&
        value >= 20 &&
        value <= sourceMax &&
        value == value.truncate()) {
      return 4;
    }
    return _requireTime(value, mode, location);
  }

  static int _requireTime(num value, int mode, String location) {
    if (acceptsStudioValue(_timeParameter, value, {_modeSlot: mode})) {
      return value.toInt();
    }
    final range = (mode & _syncMask) != 0
        ? 'a valid note division'
        : 'a whole value from 20 to 1000 ms';
    throw FormatException(
      '$location Delay Time must be $range in Studio Delay.',
    );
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
