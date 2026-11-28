import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/preset_session.dart';
import '../model/preset_archive.dart';
import '../model/preset_bundle.dart';
import '../model/preset_json.dart';
import '../model/preset_ref.dart';
import 'data_providers.dart';
import 'device_providers.dart';
import 'file_download.dart';
import 'names_providers.dart';
import 'preset_providers.dart';
import 'preset_storage.dart';
import 'preset_workflows.dart';

final activeSetlistProvider = StateProvider<List<int>>(
  (_) => List.generate(10, (i) => i + 1),
);
final useSetlistProvider = StateProvider<bool>((_) => false);
final hideUnusedPresetsProvider = StateProvider<bool>((_) => false);

PresetSession _session(WidgetRef ref) {
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null || !ref.read(connectionStateProvider)) {
    throw StateError('Connect a supported device first');
  }
  final session = PresetSession(
    ref.read(deviceServiceProvider),
    data,
    ref.read(effectiveDeviceModelProvider),
  );
  session.requireSupportedModel();
  return session;
}

void _requireIdle(WidgetRef ref, {bool allowEdits = false}) {
  if (ref.read(presetLoadingProvider)) {
    throw StateError('Wait for the current operation');
  }
  if (!allowEdits && ref.read(presetModifiedProvider)) {
    throw StateError('Save current edits before switching slots');
  }
}

Future<void> _restoreSelection(
  WidgetRef ref,
  PresetSession session,
  PresetRef? original,
) async {
  try {
    if (original != null) {
      await session.select(original);
      ref.read(currentPresetProvider.notifier).state = original;
      await refreshDecodedState(ref);
    }
  } catch (_) {
    ref.read(currentPresetProvider.notifier).state = null;
  }
}

Future<Map<String, dynamic>> captureCurrentDocument(WidgetRef ref) async {
  final current = ref.read(currentPresetProvider);
  if (current == null) throw StateError('Load a preset first');
  final name =
      ref.read(presetDraftNameProvider) ??
      ref.read(presetNamesProvider)[current] ??
      current.label;
  final doc = (await _session(ref).capture(name)).document;
  doc['sourceDevice'] = ref.read(effectiveDeviceModelProvider).name;
  doc['externalAssets'] = [
    for (final fx in importedPresetFromJson(
      doc,
      ref.read(dataAssetsProvider).value!,
    ).selectedEffects.values)
      if ((fx >= 416 && fx <= 420) || (fx >= 901 && fx <= 905))
        {
          'effectId': fx,
          'name': ref.read(userNamesProvider)[fx],
          'embedded': false,
        },
  ];
  return doc;
}

Future<void> saveCurrentToLibrary(WidgetRef ref) async {
  _requireIdle(ref, allowEdits: true);
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final doc = await captureCurrentDocument(ref);
    await (await ref.read(presetStorageProvider.future)).addLibrary(doc);
    ref.read(presetLoadStatusProvider.notifier).state =
        'Saved to Software Library only; hardware unchanged';
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<PresetArchive> captureUserSlots(WidgetRef ref, List<int> slots) async {
  _requireIdle(ref);
  final session = _session(ref);
  final original = ref.read(currentPresetProvider);
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final names = await session.readNames();
    final docs = <int, Map<String, dynamic>>{};
    for (final slot in slots) {
      final preset = PresetRef(.user, slot);
      ref.read(presetLoadStatusProvider.notifier).state =
          'Reading ${preset.label} (${docs.length + 1}/${slots.length})…';
      await session.select(preset);
      final doc = (await session.capture(
        names[preset] ?? preset.label,
      )).document;
      doc['externalAssets'] = [
        for (final fx in importedPresetFromJson(
          doc,
          session.data,
        ).selectedEffects.values)
          if ((fx >= 416 && fx <= 420) || (fx >= 901 && fx <= 905))
            {
              'effectId': fx,
              'name': ref.read(userNamesProvider)[fx],
              'embedded': false,
            },
      ];
      docs[slot] = doc;
    }
    return PresetArchive(deviceModel: session.model.name, slots: docs);
  } finally {
    await _restoreSelection(ref, session, original);
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<void> exportUserSlots(WidgetRef ref, List<int> slots) async {
  final archive = await captureUserSlots(ref, slots);
  final document = archive.toJson();
  PresetArchive.fromJson(
    jsonDecode(jsonEncode(document)) as Map<String, dynamic>,
  );
  final path = await saveBytesFile(
    fileName: 'PocketManager_User_${slots.length}_presets.json',
    bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(document)),
    extensions: const ['json'],
  );
  ref.read(presetLoadStatusProvider.notifier).state = path == null
      ? 'Export cancelled'
      : 'Exported ${slots.length} User presets; custom IR/NAM audio files must be backed up separately';
}

void validateExternalAssets(WidgetRef ref, Map<String, dynamic> doc) {
  final data = ref.read(dataAssetsProvider).value;
  if (data == null) throw StateError('Parameter data is not ready');
  final selected = importedPresetFromJson(doc, data).selectedEffects.values;
  final dependencies = (doc['externalAssets'] as List?) ?? const [];
  for (final id in selected) {
    if (((id >= 416 && id <= 420) || (id >= 901 && id <= 905)) &&
        !dependencies.any((asset) => asset['effectId'] == id)) {
      throw FormatException(
        'Custom IR/NAM slot $id has no dependency name. Back up or match the original custom asset before loading.',
      );
    }
  }
  for (final value in (doc['externalAssets'] as List?) ?? const []) {
    final asset = (value as Map).cast<String, dynamic>();
    final id = asset['effectId'] as int;
    final name = asset['name'] as String?;
    if (name == null || ref.read(userNamesProvider)[id] != name) {
      throw FormatException(
        'Custom IR/NAM slot $id must match the backup before restoration',
      );
    }
  }
}

Future<void> restoreUserArchive(WidgetRef ref, PresetArchive archive) async {
  _requireIdle(ref);
  final session = _session(ref);
  if (archive.deviceModel != session.model.name) {
    throw const FormatException('Restore only to the same device model');
  }
  final targets = {
    for (final entry in archive.slots.entries)
      entry.key: PresetSnapshot(entry.value),
  };
  for (final entry in archive.slots.values) {
    validateExternalAssets(ref, entry);
  }
  final original = ref.read(currentPresetProvider);
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final backup = await writePresetTargets(ref, session, targets);
    ref.read(presetNamesProvider.notifier).state = {
      ...ref.read(presetNamesProvider),
      for (final entry in targets.entries)
        PresetRef(.user, entry.key): entry.value.name,
    };
    ref.read(presetLoadStatusProvider.notifier).state =
        'Restored and verified ${targets.length} slots. Recovery: $backup';
  } finally {
    await _restoreSelection(ref, session, original);
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<void> duplicateCurrentTo(
  WidgetRef ref,
  int target, {
  bool clear = false,
}) async {
  _requireIdle(ref);
  final session = _session(ref);
  final original = ref.read(currentPresetProvider);
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    Map<String, dynamic> doc;
    if (clear) {
      await session.select(const PresetRef(.factory, 1));
      doc = (await session.capture('Empty')).document;
      if (doc['ampMode'] == 'Clone') {
        throw StateError(
          'The factory template uses Clone mode; initialization is unavailable without a verified normal-mode template',
        );
      }
      for (final module in (doc['modules'] as Map).values) {
        (module as Map)['enabled'] = false;
      }
      doc['footswitches'] = {'fs1Mask': 0, 'fs2Mask': 0};
      doc['presetVolume'] = 75;
      doc['presetBpm'] = 120;
    } else {
      doc = await captureCurrentDocument(ref);
    }
    await writePresetTargets(ref, session, {target: PresetSnapshot(doc)});
    ref.read(presetNamesProvider.notifier).state = {
      ...ref.read(presetNamesProvider),
      PresetRef(.user, target): doc['presetName'] as String,
    };
    ref.read(presetLoadStatusProvider.notifier).state =
        '${clear ? 'Initialized' : 'Duplicated to'} P${target.toString().padLeft(2, '0')} and verified. The physical slot still exists.';
  } finally {
    await _restoreSelection(ref, session, original);
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<void> loadLibraryDocument(
  WidgetRef ref,
  Map<String, dynamic> doc,
) async {
  _requireIdle(ref);
  final session = _session(ref);
  validateExternalAssets(ref, doc);
  final preset = importedPresetFromJson(doc, session.data);
  session.plan(preset);
  if (ref.read(currentPresetProvider) == null) {
    throw StateError('Load a hardware preset first');
  }
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    ref.read(presetModifiedProvider.notifier).state = true;
    await session.apply(preset);
    await refreshDecodedState(ref);
    ref.read(presetDraftNameProvider.notifier).state = preset.presetName;
    ref.read(presetLoadStatusProvider.notifier).state =
        'Loaded Software Library preset into current edits. Save chooses the hardware destination.';
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

Future<({PresetArchive presets, PresetBundle? bundle})?>
chooseBackupFile() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    withData: true,
  );
  final bytes = result?.files.single.bytes;
  if (bytes == null) return null;
  if (bytes.length > 100 * 1024 * 1024) {
    throw const FormatException('Backup exceeds 100 MB');
  }
  final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  if (doc['format'] == 'pocket-manager-bundle') {
    final bundle = PresetBundle.fromJson(doc);
    return (presets: bundle.presets, bundle: bundle);
  }
  return (presets: PresetArchive.fromJson(doc), bundle: null);
}

Future<PresetArchive?> chooseArchiveFile() async =>
    (await chooseBackupFile())?.presets;

Future<void> setSetlistEnabled(WidgetRef ref, bool enabled) async {
  final slots = List<int>.of(ref.read(activeSetlistProvider));
  try {
    await (await ref.read(presetStorageProvider.future)).update((s) {
      s['setlist'] = slots;
      s['useSetlist'] = enabled;
    });
    if (!ref.context.mounted) return;
    ref.read(useSetlistProvider.notifier).state = enabled;
    ref.read(presetLoadStatusProvider.notifier).state = enabled
        ? 'Setlist loop enabled · keep the app connected'
        : 'Setlist loop disabled';
  } catch (e) {
    if (ref.context.mounted) {
      ref.read(presetLoadStatusProvider.notifier).state =
          'Could not save setlist: $e';
    }
  }
}

Future<void> importLibraryFiles(WidgetRef ref) async {
  _requireIdle(ref, allowEdits: true);
  final data = await ref.read(dataAssetsProvider.future);
  final files = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    allowMultiple: true,
    withData: true,
  );
  if (files == null) return;
  final docs = <Map<String, dynamic>>[];
  for (final file in files.files) {
    if (file.bytes == null) {
      throw FormatException('Could not read ${file.name}');
    }
    final doc = jsonDecode(utf8.decode(file.bytes!)) as Map<String, dynamic>;
    if (doc['format'] == 'tonedock-slot-backup') {
      docs.addAll(PresetArchive.fromJson(doc).slots.values);
    } else if (doc['format'] == 'tonedock-library') {
      final payload = Map<String, dynamic>.from(doc)..remove('checksum');
      if (doc['version'] != 1) {
        throw const FormatException('Unsupported Library version');
      }
      if (doc['checksum'] != presetChecksum(payload)) {
        throw const FormatException('Library checksum mismatch');
      }
      docs.addAll((doc['presets'] as List).cast<Map<String, dynamic>>());
    } else {
      docs.add(doc);
    }
  }
  // 全批先驗證，避免第十個檔案壞掉時只匯入前九個。
  for (final doc in docs) {
    validateCompletePreset(importedPresetFromJson(doc, data), data);
  }
  final storage = await ref.read(presetStorageProvider.future);
  await storage.update((state) {
    state['library'] = [
      ...(state['library'] as List),
      for (final e in docs)
        {
          'id': '${DateTime.now().microsecondsSinceEpoch}-${docs.indexOf(e)}',
          'preset': e,
        },
    ];
  });
  ref.read(presetLoadStatusProvider.notifier).state =
      'Imported ${docs.length} presets to Software Library; no hardware writes';
}

Future<void> exportLibrary(PresetStorage storage) async {
  final payload = <String, dynamic>{
    'format': 'tonedock-library',
    'version': 1,
    'presets': [for (final e in storage.read()['library'] as List) e['preset']],
  };
  final doc = {...payload, 'checksum': presetChecksum(payload)};
  await saveBytesFile(
    fileName: 'PocketManager_Software_Library.json',
    bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(doc)),
    extensions: const ['json'],
  );
}
