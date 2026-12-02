import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/firmware_profile.dart';
import '../device/preset_rename.dart';
import '../device/preset_session.dart';
import '../device/preset_transaction.dart';
import '../model/preset_json.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../model/slot_move.dart';
import '../protocol/preset_name_codec.dart';
import 'data_providers.dart';
import 'device_providers.dart';
import 'file_download.dart';
import 'names_providers.dart';
import 'preset_manager.dart';
import 'preset_providers.dart';
import 'preset_storage.dart';
import 'preset_workflows.dart';

String presetFileName(String name) {
  final safe = name
      .replaceAll(RegExp(r'[^a-zA-Z0-9 _-]'), '_')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  return '${safe.isEmpty ? 'preset' : safe}.json';
}

/// Read the hardware under the same busy gate as Save. Never export a mixture
/// of an old decoded dump and optimistic edits while a load/import is running.
Future<void> exportPreset(WidgetRef ref) async {
  if (ref.read(presetLoadingProvider) || !ref.read(connectionStateProvider)) {
    return;
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  final current = ref.read(currentPresetProvider);
  if (data == null || current == null) return;
  final status = ref.read(presetLoadStatusProvider.notifier);
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final name =
        ref.read(presetDraftNameProvider) ??
        ref.read(presetNamesProvider)[current] ??
        current.label;
    final session = PresetSession(
      ref.read(deviceServiceProvider),
      data,
      ref.read(effectiveDeviceModelProvider),
    );
    final snapshot = await session.capture(name);
    final doc = snapshot.document;
    doc['sourceDevice'] = ref.read(effectiveDeviceModelProvider).name;
    final firmware = ref.read(firmwareProfileProvider);
    doc['sourceFirmwareProfile'] = firmware.name;
    if (firmware != FirmwareProfile.stock133) {
      doc['presetCompleteness'] = 'stock-subset-diagnostic-only';
    }
    doc['externalAssets'] = [
      for (final fx in importedPresetFromJson(doc, data).selectedEffects.values)
        if ((fx >= 416 && fx <= 420) || (fx >= 901 && fx <= 905))
          {
            'effectId': fx,
            'name': ref.read(userNamesProvider)[fx],
            'embedded': false,
          },
    ];
    final path = await saveBytesFile(
      fileName: presetFileName(name),
      bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(doc)),
      dialogTitle: 'Export current edits',
      extensions: const ['json'],
    );
    if (path != null) {
      status.state = firmware == FirmwareProfile.stock133
          ? 'Exported current edits to $path (custom IR/NAM audio is not embedded)'
          : 'Exported stock-compatible diagnostic data to $path. CFW scenes, extra models, IR/Clone data and global settings are not included; do not restore this as a complete preset.';
    }
  } catch (e) {
    status.state = 'Export failed: $e';
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// Import only changes the live editor. It retains the imported name for Save
/// and refuses incomplete/unavailable commands before mutating the hardware.
Future<void> importPreset(WidgetRef ref) async {
  if (ref.read(presetLoadingProvider) || !ref.read(connectionStateProvider)) {
    return;
  }
  final firmware = ref.read(firmwareProfileProvider);
  if (!canWriteCompletePreset(firmware)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        completePresetWriteBlockReason(firmware);
    return;
  }
  if (ref.read(presetModifiedProvider)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        'Save or export current edits before importing another preset';
    return;
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null) return;
  final status = ref.read(presetLoadStatusProvider.notifier);
  ref.read(presetLoadingProvider.notifier).state = true;
  var started = false;
  try {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import preset',
      type: .custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final bytes = res?.files.single.bytes;
    if (bytes == null) return;
    final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (doc['presetCompleteness'] == 'stock-subset-diagnostic-only') {
      throw const FormatException(
        'This export is diagnostic only and cannot be reimported as a complete preset.',
      );
    }
    final firmware = ref.read(firmwareProfileProvider);
    if (!canWriteCompletePreset(firmware)) {
      throw StateError(completePresetWriteBlockReason(firmware));
    }
    final imported = importedPresetFromJson(doc, data);
    final session = PresetSession(
      ref.read(deviceServiceProvider),
      data,
      ref.read(effectiveDeviceModelProvider),
    );
    session.plan(imported);
    validateExternalAssets(ref, doc);
    if (ref.read(currentPresetProvider) == null) {
      throw StateError('Load a preset first');
    }
    started = true;
    ref.read(presetModifiedProvider.notifier).state = true;
    await session.apply(imported);
    await refreshDecodedState(ref);
    ref.read(presetDraftNameProvider.notifier).state =
        imported.presetName.isEmpty ? null : imported.presetName;
    status.state = 'Imported current edits. Use Save to choose a User slot.';
  } catch (e) {
    status.state = 'Import failed: $e';
    if (started) {
      ref.read(presetModifiedProvider.notifier).state = true;
      await refreshDecodedState(ref);
    }
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// 實體槽位採連續插入排序。所有原始內容先備份，之後才開始寫入。
/// 韌體沒有原子交易，因此失敗時停止，讓使用者依備份逐槽復原。
Future<bool> movePresetSlots(
  WidgetRef ref,
  int source,
  int boundary, {
  List<int>? visibleSlots,
}) async {
  final firmware = ref.read(firmwareProfileProvider);
  if (!canWriteCompletePreset(firmware)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        completePresetWriteBlockReason(firmware);
    return false;
  }
  if (ref.read(presetLoadingProvider) ||
      !ref.read(connectionStateProvider) ||
      ref.read(presetModifiedProvider)) {
    return false;
  }
  final mapping = visibleSlots == null
      ? planSlotMove(source, boundary)
      : planVisibleSlotMove(source, boundary, visibleSlots);
  if (mapping.isEmpty) return true;
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null) return false;
  final original = ref.read(currentPresetProvider);
  final session = PresetSession(
    ref.read(deviceServiceProvider),
    data,
    ref.read(effectiveDeviceModelProvider),
  );
  final status = ref.read(presetLoadStatusProvider.notifier);
  ref.read(presetLoadingProvider.notifier).state = true;
  final snapshots = <int, PresetSnapshot>{};
  final names = <PresetRef, String>{};
  var completed = false;
  String? backup;
  try {
    session.requireSupportedModel();
    names.addAll(
      await session.readNames(
        onAttempt: (attempt) =>
            status.state = 'Reading hardware preset names ($attempt/3)…',
      ),
    );
    final slots = mapping.keys.toList()..sort();
    for (final slot in slots) {
      final preset = PresetRef(.user, slot);
      final name = names[preset];
      if (name == null ||
          name.isEmpty ||
          normalizedPresetName(PresetNameCodec(data.characters), name) !=
              name) {
        throw StateError(
          'Read a valid name for ${preset.label} before moving it',
        );
      }
      status.state = 'Reading ${preset.label} for backup…';
      await session.select(preset);
      snapshots[slot] = await session.capture(name);
    }
    backup = await writePresetTargets(
      ref,
      session,
      {for (final entry in mapping.entries) entry.key: snapshots[entry.value]!},
      verifiedNames: names,
      originalSnapshots: snapshots,
    );
    ref.read(presetNamesProvider.notifier).state = {
      ...names,
      for (final e in mapping.entries)
        PresetRef(.user, e.key): snapshots[e.value]!.name,
    };
    completed = true;
    status.state =
        'Verified ${mapping.length} reordered slots. Backup: $backup';
    return true;
  } catch (e) {
    if (e is PresetWriteFailure) {
      status.state =
          'Move incomplete. Verified slots: ${e.verified.join(', ')}. Slot ${e.uncertainSlot} may have changed. Recovery: ${e.backupId}. Restore affected slots from Recovery. ${e.cause}';
    } else {
      status.state = 'Move stopped before destination writes. $e';
    }
    return false;
  } finally {
    var restore = original;
    if (completed && original?.bank == .user) {
      for (final e in mapping.entries) {
        if (e.value == original!.number) restore = PresetRef(.user, e.key);
      }
    }
    try {
      if (restore != null) {
        await session.select(restore);
        ref.read(currentPresetProvider.notifier).state = restore;
        await refreshDecodedState(ref);
      } else {
        ref.read(currentPresetProvider.notifier).state = null;
      }
    } catch (_) {
      ref.read(currentPresetProvider.notifier).state = null;
      status.state = '${status.state} Reconnect to resync selection.';
    }
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<bool> renamePresetSlot(
  WidgetRef ref,
  PresetRef target,
  String name,
) async {
  final firmware = ref.read(firmwareProfileProvider);
  if (!canWriteCompletePreset(firmware)) {
    ref.read(presetLoadStatusProvider.notifier).state =
        completePresetWriteBlockReason(firmware);
    return false;
  }
  if (target.bank != .user ||
      ref.read(presetLoadingProvider) ||
      ref.read(presetModifiedProvider) ||
      !ref.read(connectionStateProvider)) {
    return false;
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null) return false;
  final codec = PresetNameCodec(data.characters);
  if (name.trim().isEmpty ||
      name.trim().length > 10 ||
      normalizedPresetName(codec, name) != name.trim()) {
    ref.read(presetLoadStatusProvider.notifier).state =
        'Use 1–10 supported device characters';
    return false;
  }
  final original = ref.read(currentPresetProvider);
  final session = PresetSession(
    ref.read(deviceServiceProvider),
    data,
    ref.read(effectiveDeviceModelProvider),
  );
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final storage = await ref.read(presetStorageProvider.future);
    await renameStoredPreset(
      session,
      target.number,
      name.trim(),
      persistBackup: storage.journal,
    );
    ref.read(presetNamesProvider.notifier).state = {
      ...ref.read(presetNamesProvider),
      target: name.trim(),
    };
    ref.read(presetLoadStatusProvider.notifier).state =
        'Verified ${target.label}: ${name.trim()}';
    return true;
  } catch (e) {
    ref.read(presetLoadStatusProvider.notifier).state =
        'Rename could not be verified: $e';
    return false;
  } finally {
    try {
      final restore = original ?? target;
      await session.select(restore);
      ref.read(currentPresetProvider.notifier).state = restore;
      await refreshDecodedState(ref);
    } catch (_) {
      ref.read(currentPresetProvider.notifier).state = null;
    }
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}
