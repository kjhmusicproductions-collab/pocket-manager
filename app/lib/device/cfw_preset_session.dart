import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../model/command_library.dart';
import '../model/preset_archive.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/cfw_asset_frames.dart';
import '../protocol/cfw_preset_data.dart';
import '../protocol/preset_name_codec.dart';
import '../protocol/save_preset_frame.dart';
import '../protocol/sysex_write_frame.dart';
import 'device_service.dart';

/// Saves the pedal's own edit buffer. Stock snapshots would omit CFW data,
/// including Scene on/off states and effect values.
class CfwPresetSession {
  CfwPresetSession(
    this.service,
    this.commands,
    this.codec, {
    this.settle = const Duration(milliseconds: 600),
  }) : _epoch = service.connectionEpoch;

  final DeviceService service;
  final CommandLibrary commands;
  final PresetNameCodec codec;
  final Duration settle;
  final int _epoch;

  Future<void> _checkSlot(int slot) async {
    _checkConnection();
    final hex = await service.requestPresetIndex();
    _checkConnection();
    final bytes = hex == null ? null : CfwAssetFrames.payload(hex);
    if (bytes == null ||
        bytes.length < 3 ||
        bytes[0] != 0x12 ||
        bytes[1] != 0x43 ||
        bytes[2] != slot - 1) {
      throw StateError('The selected hardware slot could not be confirmed.');
    }
  }

  void _checkConnection() {
    if (service.connectionEpoch != _epoch) {
      throw StateError(
        'The connection changed. Reconnect before trying again.',
      );
    }
  }

  Future<Uint8List> _read(CfwPresetRead kind, int slot) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      _checkConnection();
      final bytes = await service.requestCfwPresetData(kind, slot);
      _checkConnection();
      if (bytes != null) return bytes;
    }
    final description = switch (kind) {
      CfwPresetRead.record => 'the stored preset',
      CfwPresetRead.storedScenes => 'the stored Scenes',
      CfwPresetRead.liveScenes => 'the active Scenes',
    };
    throw StateError('The pedal did not return $description after two reads.');
  }

  Future<void> _ack(String frame, String operation) async {
    _checkConnection();
    final ok = await service.sendCfwPresetCommand(frame);
    _checkConnection();
    if (!ok) throw StateError('$operation was not acknowledged.');
  }

  /// Scene switches are model-independent. Lock the Scene settings across
  /// selection and Save so an incomplete pedal read cannot hide an override.
  Future<void> selectStudioEffect(
    PresetRef preset,
    int module,
    String frame, {
    CfwPresetScenes? expectedScenes,
    void Function(CfwPresetScenes)? rememberScenes,
  }) async {
    final index = preset.number + (preset.bank == .factory ? 50 : 0);
    await service.flushWrites();
    await _checkSlot(index);
    final scenes = CfwPresetScenes.decode(
      await _read(.liveScenes, preset.number),
    );
    _checkSceneBaseline(scenes, expectedScenes);
    scenes.ensureModelCanChange(module);
    if (preset.bank == .user) {
      final stored = CfwPresetScenes.decode(
        await _read(.storedScenes, preset.number),
      );
      if (!scenes.matchesStored(stored)) {
        throw StateError('Active Scenes differ from the stored preset.');
      }
    }
    await _checkSlot(index);
    await _ack(buildSysexWriteFrame([0x11, 0x32, 0]), 'Selecting Base');
    await _checkSlot(index);
    // Keep the snapshot even if selection succeeds but its readback fails.
    rememberScenes?.call(scenes);
    await _ack(frame, 'Selecting the effect');
    await _checkSlot(index);
    if (!scenes.sameSettingsAs(
      CfwPresetScenes.decode(await _read(.liveScenes, preset.number)),
    )) {
      throw StateError('The pedal returned different Scenes after selection.');
    }
  }

  void _checkSceneBaseline(CfwPresetScenes scenes, CfwPresetScenes? expected) {
    if (expected != null && !scenes.sameSettingsAs(expected)) {
      throw StateError(
        'Scene settings changed after a model edit. Reload the saved preset before editing again.',
      );
    }
  }

  Future<void> saveInPlace(
    int slot,
    String name, {
    required Future<String> Function(Map<String, dynamic>) persistBackup,
    CfwPresetScenes? expectedScenes,
    void Function(CfwPresetData)? verifyEdits,
    void Function(String)? onProgress,
  }) async {
    if (name.isEmpty ||
        name.length > 10 ||
        normalizedPresetName(codec, name) != name) {
      throw const FormatException(
        'Use 1–10 device-supported characters for the preset name.',
      );
    }
    String? backup;
    final label = 'P${slot.toString().padLeft(2, '0')}';
    final frame = SavePresetFrame(codec).build(name: name, presetNumber: slot);
    try {
      onProgress?.call('Reading $label and its Scenes…');
      await service.flushWrites();
      await _checkSlot(slot);
      final record = await _read(.record, slot);
      final original = CfwPresetData.fromFlash(record);
      final stored = CfwPresetScenes.decode(await _read(.storedScenes, slot));
      final scenes = CfwPresetScenes.decode(await _read(.liveScenes, slot));
      _checkSceneBaseline(scenes, expectedScenes);
      if (!scenes.matchesStored(stored)) {
        throw StateError(
          'The live Scenes differ from the stored Scenes. Save scene edits on the pedal first.',
        );
      }

      // Inspect the Base after leaving the current scene, without touching
      // the saved presets or sending a scene parameter write.
      await _checkSlot(slot);
      await _ack(buildSysexWriteFrame([0x11, 0x32, 0]), 'Selecting Base');
      final dump = await service.requestStateDump(
        timeout: const Duration(seconds: 3),
      );
      _checkConnection();
      if (dump == null) {
        throw StateError('The pedal did not return the Base preset.');
      }
      final live = CfwPresetData.fromLive(dump);
      scenes.ensureCanSave(live, original);
      verifyEdits?.call(live);
      if (!scenes.sameSettingsAs(
        CfwPresetScenes.decode(await _read(.liveScenes, slot)),
      )) {
        throw StateError('The live Scenes changed while preparing the save.');
      }

      backup = await persistBackup(
        _recovery(
          slot,
          original.name!,
          record,
          stored.modules.isNotEmpty ? stored : expectedScenes ?? scenes,
        ),
      );
      await _checkSlot(slot);
      onProgress?.call('Saving $label on the pedal…');
      await _ack(frame, 'Save');
      await Future<void>.delayed(settle);
      final persisted = CfwPresetData.fromFlash(await _read(.record, slot));
      final difference = live.difference(persisted);
      if (difference != null || persisted.name != name) {
        throw StateError(
          'Flash readback differs for ${difference ?? 'the preset name'}.',
        );
      }

      onProgress?.call('Verifying Scenes in $label…');
      final savedScenes = CfwPresetScenes.decode(
        await _read(.storedScenes, slot),
      );
      if (!scenes.matchesStored(savedScenes)) {
        throw StateError('Stored Scene values differ after saving.');
      }
      // Only reload once the flash copy matches. Read the edit buffer again
      // after selecting the saved slot to confirm on/off Scenes as well.
      await _checkSlot(slot);
      final select = commands.presetSelect(.user, slot);
      if (select == null) {
        throw StateError('Could not select $label to verify Scenes.');
      }
      await _ack(select, 'Reloading $label');
      await Future<void>.delayed(settle);
      await _checkSlot(slot);
      if (!scenes.sameSettingsAs(
        CfwPresetScenes.decode(await _read(.liveScenes, slot)),
      )) {
        throw StateError('Scene readback differs after reloading.');
      }
    } catch (error) {
      if (backup == null) rethrow;
      final reason = error is StateError ? error.message : '$error';
      throw StateError(
        '$reason Recovery $backup is available in Preset Manager.',
      );
    }
  }

  Map<String, dynamic> _recovery(
    int slot,
    String name,
    Uint8List record,
    CfwPresetScenes scenes,
  ) {
    final backup = <String, dynamic>{
      'type': 'sonicmaster-cfw-backup',
      'format': 1,
      'app': 'Pocket Manager',
      'created': DateTime.now().toUtc().toIso8601String(),
      'pedal': {
        'model': 'Pocket Master',
        'cfwTag': 'CFW1.1.5',
        'irSlots': 10,
        'cloneSlots': 10,
      },
      'sections': {'presets': 'complete', 'scenes': 'complete'},
      'presets': [
        {
          'index': slot - 1,
          'label': 'P${slot.toString().padLeft(2, '0')}',
          'name': name,
          'record': base64Encode(record),
          'sha256': sha256.convert(record).toString(),
          'scenes': base64Encode(scenes.raw),
          'scenesSha256': sha256.convert(scenes.raw).toString(),
        },
      ],
      'sha256': '',
    };
    backup['sha256'] = presetChecksum(backup);
    return backup;
  }
}
