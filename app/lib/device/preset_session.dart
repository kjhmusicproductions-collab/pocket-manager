import 'dart:convert';

import '../model/chain_order.dart';
import '../model/data_assets.dart';
import '../model/preset_json.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/footswitch_frame.dart';
import '../protocol/name_dump_decoder.dart';
import '../protocol/param_value_key.dart';
import '../protocol/parameter_values_decoder.dart';
import '../protocol/preset_field_frame.dart';
import '../protocol/preset_name_codec.dart';
import '../protocol/preset_state_decoder.dart';
import '../protocol/save_preset_frame.dart';
import '../protocol/selected_effects_decoder.dart';
import 'device_model.dart';
import 'device_service.dart';

/// One immutable export document, built from a single hardware dump.
class PresetSnapshot {
  PresetSnapshot(Map<String, dynamic> document)
    : _encoded = jsonEncode(document);

  final String _encoded;
  Map<String, dynamic> get document =>
      jsonDecode(_encoded) as Map<String, dynamic>;
  String get name => document['presetName'] as String;
}

/// Device operations used by save, import, export and slot exchange. Callers
/// hold the UI busy gate for the entire operation, including verification.
class PresetSession {
  PresetSession(
    this.service,
    this.data,
    this.model, {
    this.settle = const Duration(milliseconds: 600),
  }) : _epoch = service.connectionEpoch;

  final int _epoch;
  void checkConnection() {
    if (service.connectionEpoch != _epoch) {
      throw StateError(
        'Connection changed; transaction stopped. Reconnect and restore from Recovery.',
      );
    }
  }

  final DeviceService service;
  final DataAssets data;
  final DeviceModel model;
  final Duration settle;

  void requireSupportedModel() {
    if (model == DeviceModel.unknown) {
      throw StateError(
        'Unrecognized device. Choose Pocket Master or Smart Box in Settings only if it is that model.',
      );
    }
  }

  Future<Map<PresetRef, String>> readNames({
    void Function(int attempt)? onAttempt,
  }) async {
    // Name dumps span many packets, especially over BLE. A single short read
    // can expire while the device is still transmitting. Retry reads only;
    // never substitute cached names or retry a flash write automatically.
    for (var attempt = 1; attempt <= 3; attempt++) {
      checkConnection();
      onAttempt?.call(attempt);
      await service.flushWrites();
      final dump = await service.requestPresetNames(
        timeout: Duration(seconds: 6 + attempt * 2),
      );
      checkConnection();
      if (dump != null &&
          dump.length >= 30 &&
          dump.toUpperCase().substring(22, 30) == '01020400') {
        final names = decodePresetNames(dump, data.characters);
        if (List.generate(
          50,
          (i) => PresetRef(.user, i + 1),
        ).every(names.containsKey)) {
          return names;
        }
      }
      if (attempt < 3) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    throw StateError(
      'Could not verify all 50 User preset names after 3 reads (8/10/12s). No destination write may start without a complete reply. Keep the pedal connected and retry; if using Bluetooth, test USB.',
    );
  }

  Future<PresetSnapshot> capture(String name) async {
    checkConnection();
    await service.flushWrites();
    final dump = await service.requestStateDump(
      timeout: const Duration(seconds: 3),
    );
    checkConnection();
    if (dump == null) throw StateError('Preset read timed out');
    // Reject unrelated/partial DataFrames rather than decoding default fields.
    if (dump.length < 1920 ||
        !dump.toUpperCase().substring(22, 30).contains('01020401')) {
      throw StateError('Incomplete preset response');
    }
    final state = PresetStateDecoder(data.modules).decode(dump);
    if (state == null || state.chainOrder.length != 9) {
      throw StateError('Preset could not be decoded completely');
    }
    final selected = SelectedEffectsDecoder(data.signatures).decode(dump);
    final params = ParameterValuesDecoder(
      data.parameters,
    ).decode(dump, selected, data.effects);
    final doc = presetToJson(
      state: state,
      selected: selected,
      params: params,
      data: data,
      presetName: name,
    );
    // Check every required value before presenting a snapshot as complete.
    plan(importedPresetFromJson(doc, data), checkCapabilities: false);
    return PresetSnapshot(doc);
  }

  Future<void> select(PresetRef preset) async {
    checkConnection();
    final frame = data.commands.presetSelect(preset.bank, preset.number);
    if (frame == null || !await service.sendAndAwaitAck(frame)) {
      throw StateError('${preset.label}: selection not acknowledged');
    }
    await Future<void>.delayed(settle);
    checkConnection();
  }

  /// Build and validate the ENTIRE write plan before sending its first byte.
  /// No missing command, unsupported effect or silently clamped value is allowed.
  List<String> plan(ImportedPreset preset, {bool checkCapabilities = true}) {
    if (checkCapabilities) requireSupportedModel();
    validateCompletePreset(preset, data);
    if (preset.warnings.isNotEmpty) {
      throw FormatException(preset.warnings.join('; '));
    }
    if (preset.moduleStates.length != 9 || preset.selectedEffects.length != 9) {
      throw const FormatException(
        'A full preset must contain all nine modules',
      );
    }
    final frames = <String>[];
    void add(String? frame) {
      if (frame == null) {
        throw const FormatException(
          'Preset contains an unsupported value or signal chain',
        );
      }
      frames.add(frame);
    }

    add(data.commands.globalCommand('presetVolume', preset.presetVolume));
    add(
      PresetFieldFrame.build(
        field: PresetFieldFrame.bpmField,
        value: preset.presetBpm,
      ),
    );
    add(preset.isCloneMode ? data.commands.ampClone : data.commands.ampFactory);
    for (final e in preset.selectedEffects.entries) {
      if (e.key == 0 && e.value == 1) continue; // fixed Gate, no model command
      if (checkCapabilities &&
          !data.capabilities
              .availableEffectIds(data.commands, model, e.key)
              .contains(e.value)) {
        throw FormatException(
          '${data.effects.byId(e.value)?.name} is unavailable on ${data.capabilities.displayName(model)}',
        );
      }
      add(data.commands.effectType(e.key, e.value));
    }
    if (preset.chainOrder.length != 9 ||
        preset.chainOrder.toSet().length != 9) {
      throw const FormatException('Invalid signal chain');
    }
    add(
      data.commands.chainOrderCommand(
        chainKey(collapseChain(preset.chainOrder)),
      ),
    );
    for (final module in preset.parameters.entries) {
      final definition = data.effects.byId(
        preset.selectedEffects[module.key]!,
      )!;
      final toggles = {
        for (final p in definition.params)
          if (p.syncToggleAlgId != null) p.syncToggleAlgId,
      };
      final parameters = module.value.entries.toList()
        ..sort(
          (a, b) => (toggles.contains(a.key) ? 0 : 1).compareTo(
            toggles.contains(b.key) ? 0 : 1,
          ),
        );
      for (final p in parameters) {
        add(
          data.commands.parameterCommand(
            module.key,
            p.key,
            formatParamValueKey(p.value),
          ),
        );
      }
    }
    // Enable states last: model switches can reset defaults on the device.
    for (final e in preset.moduleStates.entries) {
      add(
        e.value
            ? data.commands.moduleOn(e.key)
            : data.commands.moduleOff(e.key),
      );
    }
    for (var id = 0; id < 9; id++) {
      for (final fs2 in [false, true]) {
        final mask = fs2 ? preset.fs2Mask : preset.fs1Mask;
        if (mask != null) {
          add(
            FootswitchFrame.build(
              moduleId: id,
              isFs2: fs2,
              isOn: mask & (1 << id) != 0,
            ),
          );
        }
      }
    }
    return frames;
  }

  Future<void> apply(ImportedPreset preset) async {
    final frames = plan(preset);
    for (final frame in frames) {
      checkConnection();
      await service.sendFrame(frame);
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await Future<void>.delayed(settle);
    final readback = await capture(preset.presetName);
    // Old exports omitted assignments. Compare the fields that file declares.
    final expected = _importDocument(preset);
    final actual = readback.document;
    if (preset.fs1Mask == null) actual.remove('footswitches');
    assertSamePreset(expected, actual);
  }

  Map<String, dynamic> _importDocument(ImportedPreset preset) {
    // Reuse the export schema through a normalized imported representation.
    final original = <String, dynamic>{};
    for (final e in preset.selectedEffects.entries) {
      final name = e.key == 9 ? 'Clone' : data.modules.nameOf(e.key)!;
      final definition = data.effects.byId(e.value)!;
      original[name] = {
        'enabled': preset.moduleStates[e.key == 9 ? 3 : e.key],
        'effect': definition.name,
        'parameters': {
          for (final p in definition.params)
            p.name: preset.parameters[e.key]![p.algId],
        },
      };
    }
    return {
      'version': presetJsonVersion,
      'presetName': preset.presetName,
      'ampMode': preset.isCloneMode ? 'Clone' : 'Normal',
      'presetVolume': preset.presetVolume,
      'presetBpm': preset.presetBpm,
      'signalChain': preset.chainOrder,
      'modules': original,
      if (preset.fs1Mask != null)
        'footswitches': {'fs1Mask': preset.fs1Mask, 'fs2Mask': preset.fs2Mask},
    };
  }

  Future<void> saveVerified(
    int slot,
    String name,
    PresetSnapshot expected,
  ) async {
    requireSupportedModel();
    checkConnection();
    final codec = PresetNameCodec(data.characters);
    final actualName = normalizedPresetName(codec, name);
    if (actualName.isEmpty ||
        actualName != name.trim() ||
        name.trim().length > 10) {
      throw const FormatException(
        'Use 1–10 supported characters for the device name',
      );
    }
    final frame = SavePresetFrame(
      codec,
    ).build(name: actualName, presetNumber: slot);
    if (!await service.sendAndAwaitAck(frame)) {
      throw StateError('Save not acknowledged; slot contents are unverified');
    }
    await Future<void>.delayed(settle);
    final target = PresetRef(.user, slot);
    await select(target); // Including a same-slot save: verify persisted flash.
    final actual = await capture(actualName);
    assertSamePreset(expected.document, actual.document);
    final names = await readNames();
    if (names[target] != actualName) {
      throw StateError('Saved name did not match readback; slot is unverified');
    }
  }
}

/// Order-independent structural comparison; numbers tolerate wire quantization
/// only below 0.001. Never compare JSON string key insertion order.
void assertSamePreset(
  Map<String, dynamic> expected,
  Map<String, dynamic> actual,
) {
  bool equal(dynamic a, dynamic b) {
    if (a is num && b is num) return (a - b).abs() < 0.001;
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && equal(a[k], b[k]));
    }
    if (a is List && b is List) {
      return a.length == b.length &&
          a.indexed.every((e) => equal(e.$2, b[e.$1]));
    }
    return a == b;
  }

  Map<String, dynamic> content(Map<String, dynamic> doc) => {
    for (final key in [
      'version',
      'ampMode',
      'presetVolume',
      'presetBpm',
      'modules',
      'signalChain',
      'footswitches',
    ])
      if (doc.containsKey(key)) key: doc[key],
  };
  final a = content(expected);
  final b = content(actual);
  if (!equal(a, b)) {
    throw StateError(
      'Preset readback differs: ${_presetDifference(a, b)}. Keep the backup and reconnect before recovery.',
    );
  }
}

String _presetDifference(dynamic a, dynamic b, [String path = 'preset']) {
  if (a is Map && b is Map) {
    for (final key in {...a.keys, ...b.keys}) {
      if (!a.containsKey(key) || !b.containsKey(key)) {
        return '$path.$key missing';
      }
      final difference = _presetDifference(a[key], b[key], '$path.$key');
      if (difference.isNotEmpty) return difference;
    }
    return '';
  }
  if (a is List && b is List) {
    if (a.length != b.length) return '$path length ${a.length} / ${b.length}';
    for (var i = 0; i < a.length; i++) {
      final difference = _presetDifference(a[i], b[i], '$path[$i]');
      if (difference.isNotEmpty) return difference;
    }
    return '';
  }
  if (a is num && b is num && (a - b).abs() < 0.001) return '';
  return a == b ? '' : '$path expected $a, received $b';
}
