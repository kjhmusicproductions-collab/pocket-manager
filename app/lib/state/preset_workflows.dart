import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/firmware_profile.dart';
import '../device/preset_session.dart';
import '../device/preset_transaction.dart';
import '../model/preset_json.dart';
import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/preset_name_codec.dart';
import 'device_providers.dart';
import 'names_providers.dart';
import 'preset_providers.dart';
import 'preset_storage.dart';

class SessionSlotAccess implements PresetSlotAccess {
  SessionSlotAccess(
    this.session,
    this.names, {
    this.assetNames = const {},
    this.originalSnapshots = const {},
  });
  // Only same-session, pre-write captures from movePresetSlots. No UI cache.
  final Map<int, PresetSnapshot> originalSnapshots;
  final PresetSession session;
  final Map<PresetRef, String> names;
  final Map<int, String> assetNames;
  @override
  String get model => session.model.name;
  @override
  Future<PresetSnapshot> readSlot(int slot) async {
    final preset = PresetRef(.user, slot);
    final name = names[preset];
    if (name == null) throw StateError('Could not read ${preset.label} name');
    session.checkConnection();
    final original = originalSnapshots[slot];
    if (original == null) await session.select(preset);
    final doc = (original ?? await session.capture(name)).document;
    doc['externalAssets'] = [
      for (final fx in importedPresetFromJson(
        doc,
        session.data,
      ).selectedEffects.values)
        if ((fx >= 416 && fx <= 420) || (fx >= 901 && fx <= 905))
          {'effectId': fx, 'name': assetNames[fx], 'embedded': false},
    ];
    return PresetSnapshot(doc);
  }

  @override
  void validate(PresetSnapshot snapshot) {
    session.plan(importedPresetFromJson(snapshot.document, session.data));
    final codec = PresetNameCodec(session.data.characters);
    if (snapshot.name.isEmpty ||
        snapshot.name.length > 10 ||
        normalizedPresetName(codec, snapshot.name) != snapshot.name) {
      throw const FormatException(
        'A hardware preset needs 1–10 supported characters',
      );
    }
  }

  @override
  Future<void> writeSlot(int slot, PresetSnapshot snapshot) async {
    await session.apply(
      importedPresetFromJson(snapshot.document, session.data),
    );
    await session.saveVerified(slot, snapshot.name, snapshot);
  }
}

/// 呼叫端持有 busy gate；在 local recovery 寫入並重新解析成功之前不覆寫硬體。
Future<String> writePresetTargets(
  WidgetRef ref,
  PresetSession session,
  Map<int, PresetSnapshot> targets, {
  Map<PresetRef, String>? verifiedNames,
  Map<int, PresetSnapshot> originalSnapshots = const {},
}) async {
  final firmware = ref.read(firmwareProfileProvider);
  if (!canWriteCompletePreset(firmware)) {
    throw StateError(completePresetWriteBlockReason(firmware));
  }
  session.requireSupportedModel();
  final storage = await ref.read(presetStorageProvider.future);
  await storage.update((state) {
    state['pendingDrafts'] = {
      for (final entry in targets.entries)
        entry.key.toString(): {
          ...entry.value.document,
          'externalAssets': [
            for (final fx in importedPresetFromJson(
              entry.value.document,
              session.data,
            ).selectedEffects.values)
              if ((fx >= 416 && fx <= 420) || (fx >= 901 && fx <= 905))
                {
                  'effectId': fx,
                  'name': ref.read(userNamesProvider)[fx],
                  'embedded': false,
                },
          ],
        },
    };
  });
  final names =
      verifiedNames ??
      await session.readNames(
        onAttempt: (attempt) =>
            ref.read(presetLoadStatusProvider.notifier).state =
                'Verifying hardware preset names ($attempt/3)…',
      );
  final id =
      await PresetTransaction(
        SessionSlotAccess(
          session,
          names,
          assetNames: ref.read(userNamesProvider),
          originalSnapshots: originalSnapshots,
        ),
      ).write(
        targets,
        persistBackup: storage.journal,
        progress: (done, total) =>
            ref.read(presetLoadStatusProvider.notifier).state =
                'Verified $done/$total hardware slots…',
      );
  // Draft cleanup is best effort after verified hardware success. A local
  // cleanup failure must not misreport an already committed write as untouched.
  try {
    await storage.update((state) {
      state.remove('pendingDrafts');
    });
  } catch (_) {}
  return id;
}
