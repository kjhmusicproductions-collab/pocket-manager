import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' show Tooltip, Scrollbar, Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/preset_archive.dart';
import '../model/preset_bundle.dart';
import '../model/preset_ref.dart';
import '../state/device_providers.dart';
import '../state/external_links.dart';
import '../state/file_download.dart';
import '../state/names_providers.dart';
import '../state/preset_io.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../state/preset_storage.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'preset_backup_dialog.dart';
import 'preset_export_dialog.dart';
import 'preset_rail.dart';
import 'sonic_controls.dart';

Future<void> showPresetManager(
  BuildContext context, {
  String initialTab = 'Hardware',
}) => showSonicDialog<void>(
  context: context,
  builder: (_) => PresetManagerDialog(initialTab: initialTab),
);

class PresetManagerDialog extends HookConsumerWidget {
  const PresetManagerDialog({super.key, this.initialTab = 'Hardware'});
  final String initialTab;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState(initialTab == 'Recovery' ? 'Recovery' : 'Hardware');
    final localCopies = useState(false);
    final showSlots = useState(false);
    final mediaBank = useState<String?>(null);
    final slotTools = useState(false);
    final scrollController = useScrollController();
    final busy = useState(false);
    final revision = useState(0);
    final message = useState<String?>(null);
    final target = useState(11);
    final hardwareAction = useState<({int slot, bool clear})?>(null);
    final failed = useState(false);
    final pending = useState<PresetArchive?>(null);
    final pendingBundle = useState<PresetBundle?>(null);
    final storageAsync = ref.watch(presetStorageProvider);
    final status = ref.watch(presetLoadStatusProvider);
    final connected = ref.watch(connectionStateProvider);
    final firmware = ref.watch(firmwareProfileProvider);
    final stockWrites = canWriteCompletePreset(firmware);
    final cfw = firmware == FirmwareProfile.pocketMasterCfw;
    final mediaNames = ref.watch(userNamesProvider);
    final dirty = ref.watch(presetModifiedProvider);
    final current = ref.watch(currentPresetProvider);
    Map<String, dynamic>? stored;
    String? readError = storageAsync.hasError
        ? 'Local storage unavailable: ${storageAsync.error}'
        : null;
    try {
      stored = storageAsync.valueOrNull?.read();
    } catch (e) {
      readError = e.toString();
    }
    Future<void> run(Future<void> Function() operation) async {
      busy.value = true;
      message.value = null;
      failed.value = false;
      try {
        await operation();
        if (context.mounted) {
          message.value = ref.read(presetLoadStatusProvider) ?? 'Done';
        }
      } catch (e) {
        failed.value = true;
        message.value = e.toString();
        ref.read(presetLoadStatusProvider.notifier).state = e.toString();
      } finally {
        if (context.mounted) {
          busy.value = false;
          revision.value++;
        }
      }
    }

    Widget button(
      String label,
      Future<void> Function() operation, {
      bool enabled = true,
      bool accent = false,
    }) => SonicButton(
      label: label,
      isAccent: accent,
      onPressed: !busy.value && enabled ? () => run(operation) : null,
    );
    final sections = <Widget>[];
    if (tab.value == 'Hardware') {
      sections.addAll([
        Text(
          current == null
              ? 'No hardware preset loaded'
              : 'Current hardware slot: ${current.label}${dirty ? ' · unsaved edits' : ''}',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        const Text(
          'Save writes the current User slot. Choose a destination below to duplicate or initialize; originals are backed up and verified.',
          style: AppText.uiHint,
        ),
        if (!stockWrites) ...[
          const SizedBox(height: 8),
          Text(
            '${completePresetWriteBlockReason(firmware)} Complete CFW backup is available in its own editor; this app cannot yet export its scenes or ten IR/Clone slots.',
            style: AppText.uiHint.copyWith(color: Palette.info),
          ),
        ],
        if (firmware != FirmwareProfile.unconfirmed) ...[
          const SizedBox(height: 12),
          SonicSurface(
            radius: 16,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('IR & Clone slots', style: AppText.uiBody),
                const SizedBox(height: 6),
                if (cfw)
                  const Text(
                    'CFW has 10 slots in each bank. Use the CFW editor to read names, upload or back up the files.',
                    style: AppText.uiHint,
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final bank in ['IR', 'Clone'])
                      SonicButton(
                        label: '$bank · ${documentedUserAssetSlots(firmware)}',
                        height: 36,
                        isAccent: mediaBank.value == bank,
                        onPressed: () => mediaBank.value =
                            mediaBank.value == bank ? null : bank,
                      ),
                  ],
                ),
                if (mediaBank.value case final bank?) ...[
                  const SizedBox(height: 8),
                  for (
                    var slot = 1;
                    slot <= documentedUserAssetSlots(firmware);
                    slot++
                  )
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '$bank ${slot.toString().padLeft(2, '0')} · ${(!cfw && connected ? mediaNames[(bank == 'IR' ? 415 : 900) + slot] : null) ?? 'Name unavailable'}',
                        style: AppText.uiHint,
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SonicButton(
                      label: 'Browse TONE3000 ↗',
                      onPressed: kIsWeb
                          ? () => openExternalPage('https://www.tone3000.com/')
                          : null,
                    ),
                    if (cfw)
                      SonicButton(
                        label: connected
                            ? 'Disconnect to open CFW editor'
                            : 'Open CFW editor ↗',
                        onPressed: kIsWeb && !connected
                            ? () => openExternalPage(
                                'https://pocketmaster-cfw.guitar-training-generator.com/app/',
                              )
                            : null,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Palette.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                SonicIconButton(
                  icon: Icons.file_open_outlined,
                  caption: 'Import',
                  label:
                      'Import preset JSON into current edits. Save to write a User slot.',
                  onPressed:
                      !busy.value &&
                          stockWrites &&
                          connected &&
                          current != null &&
                          !dirty
                      ? () => run(() => importPreset(ref))
                      : null,
                ),
                SonicIconButton(
                  icon: Icons.file_download_outlined,
                  caption: 'Export',
                  label: 'Export the current preset or the active setlist',
                  onPressed: !busy.value
                      ? () => run(() => showPresetExportDialog(context))
                      : null,
                ),
                SonicIconButton(
                  icon: Icons.inventory_2_outlined,
                  caption: 'Backup',
                  label: 'Backup all User presets and original IR/NAM files',
                  onPressed: !busy.value && stockWrites
                      ? () => run(() => showPresetBackupDialog(context))
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        button(
          slotTools.value
              ? 'Hide slot tools'
              : 'Slot tools · Duplicate / Initialize',
          () async {
            slotTools.value = !slotTools.value;
          },
        ),
        if (slotTools.value) ...[
          const SizedBox(height: 12),
          const Text('Destination User slot', style: AppText.uiLabel),
          const SizedBox(height: 6),
          SonicDropdown<int>(
            value: target.value,
            width: 220,
            isEnabled: !busy.value,
            items: [
              for (var n = 1; n <= 50; n++)
                (value: n, label: PresetRef(.user, n).label),
            ],
            onChanged: (v) => target.value = v,
          ),
          const SizedBox(height: 8),
          const Text(
            'Duplicate copies the loaded sound. Initialize replaces the destination with a bypassed template; it does not remove a physical slot. Both create a local recovery backup before writing.',
            style: AppText.uiHint,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button(
                'Duplicate to ${PresetRef(.user, target.value).label}',
                () async {
                  hardwareAction.value = (slot: target.value, clear: false);
                },
                enabled: connected && stockWrites && !dirty && current != null,
              ),
              button(
                'Initialize ${PresetRef(.user, target.value).label}',
                () async {
                  hardwareAction.value = (slot: target.value, clear: true);
                },
                enabled: connected && stockWrites && !dirty,
              ),
            ],
          ),
          if (hardwareAction.value != null) ...[
            const SizedBox(height: 12),
            Text(
              'Replace ${PresetRef(.user, hardwareAction.value!.slot).label} with ${hardwareAction.value!.clear ? 'a bypassed template' : 'the current sound'}? Its existing content will be backed up before writing.',
              style: AppText.uiBody,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                button(
                  'Back up & replace hardware slot',
                  () async {
                    final action = hardwareAction.value!;
                    await duplicateCurrentTo(
                      ref,
                      action.slot,
                      clear: action.clear,
                    );
                    hardwareAction.value = null;
                  },
                  enabled: connected && stockWrites && !dirty,
                  accent: true,
                ),
                button('Cancel replacement', () async {
                  hardwareAction.value = null;
                }),
              ],
            ),
          ],
        ],
        const SizedBox(height: 14),
        const Text(
          'Export contains preset settings, names, chain order and footswitch assignments. Backup includes all 50 User slots plus the original IR/NAM files you attach. Hardware audio cannot currently be read back; firmware is not included.',
          style: AppText.uiHint,
        ),
      ]);
      sections.addAll([
        const SizedBox(height: 16),
        button(
          showSlots.value
              ? 'Hide hardware slots'
              : 'Hardware presets · 50 User slots',
          () async {
            showSlots.value = !showSlots.value;
          },
          enabled: connected,
        ),
        if (showSlots.value)
          PresetChipColumn(
            onPick: (preset) => run(() => pickPreset(context, ref, preset)),
          ),
        const SizedBox(height: 12),
        button(
          localCopies.value
              ? 'Hide local preset copies'
              : 'Local preset copies',
          () async {
            localCopies.value = !localCopies.value;
          },
        ),
      ]);
    }
    if (tab.value == 'Hardware' && localCopies.value) {
      final library = (stored?['library'] as List?) ?? const [];
      sections.addAll([
        const Text(
          'Local copies · stored on this computer/browser',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            button(
              'Keep current copy',
              () => saveCurrentToLibrary(ref),
              enabled: connected && current != null,
            ),
            button('Batch import JSON', () => importLibraryFiles(ref)),
            button(
              'Export local copies',
              () => exportLibrary(storageAsync.value!),
              enabled: storageAsync.hasValue && library.isNotEmpty,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (library.isEmpty)
          const Text(
            'Import presets or keep the current sound as a local copy. This does not write hardware.',
            style: AppText.uiBody,
          ),
        for (final raw in library) ...[
          Text(
            (raw['preset']['presetName'] as String?) ?? 'Untitled',
            style: AppText.uiLabel,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button(
                'Load into current edits',
                () => loadLibraryDocument(
                  ref,
                  (raw['preset'] as Map).cast<String, dynamic>(),
                ),
                enabled: connected && current != null && !dirty,
              ),
              button(
                'Delete local copy',
                () => storageAsync.value!.deleteLibrary(raw['id'] as String),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ]);
    }
    if (tab.value == 'Recovery') {
      final recovery = (stored?['recovery'] as List?) ?? const [];
      final drafts = (stored?['pendingDrafts'] as Map?) ?? const {};
      sections.addAll([
        const Text(
          'Recovery · last three automatic overwrite backups',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose a local recovery point or import an exported backup. Review its affected slots before restoring. Restoration also backs up the current destinations.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 8),
        button('Open backup JSON', () async {
          final backup = await chooseBackupFile();
          if (backup != null) {
            pending.value = backup.presets;
            pendingBundle.value = backup.bundle;
          }
        }),
        if (drafts.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(
            'Drafts from the last incomplete write · these are intended edits, not the overwritten originals',
            style: AppText.uiLabel,
          ),
          for (final entry in drafts.entries) ...[
            const SizedBox(height: 6),
            Text(
              'P${entry.key} · ${entry.value['presetName']}',
              style: AppText.uiBody,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                button('Keep local draft', () async {
                  await storageAsync.value!.addLibrary(
                    (entry.value as Map).cast<String, dynamic>(),
                  );
                  ref.read(presetLoadStatusProvider.notifier).state =
                      'Draft kept locally; hardware unchanged';
                }),
                button('Export draft', () async {
                  await saveBytesFile(
                    fileName: 'PocketManager_Draft_P${entry.key}.json',
                    bytes: utf8.encode(
                      const JsonEncoder.withIndent('  ').convert(entry.value),
                    ),
                    extensions: const ['json'],
                  );
                }),
              ],
            ),
          ],
        ],
        const SizedBox(height: 12),
        for (final raw in recovery) ...[
          Text(
            'Backup ${raw['id']} · ${(raw['backup']['slots'] as Map).length} slots',
            style: AppText.uiLabel,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              button('Review restore', () async {
                pending.value = PresetArchive.fromJson(
                  (raw['backup'] as Map).cast<String, dynamic>(),
                );
              }),
              button('Export backup', () async {
                await saveBytesFile(
                  fileName: 'PocketManager_Recovery_${raw['id']}.json',
                  bytes: utf8.encode(
                    const JsonEncoder.withIndent('  ').convert(raw['backup']),
                  ),
                  extensions: const ['json'],
                );
              }),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (pendingBundle.value != null) ...[
          Text(
            'Original files · ${pendingBundle.value!.assets.length} attached; ${pendingBundle.value!.missingReferencedAssets.length} referenced slots missing originals',
            style: AppText.uiLabel,
          ),
          const SizedBox(height: 8),
          const Text(
            'Save these originals and load them into their mapped IR/NAM slots before restoring presets. Restoring preset data alone never installs audio files. Device audio was not read by this backup. CLO files can be archived and extracted; direct CLO restoration is not enabled here.',
            style: AppText.uiHint,
          ),
          for (final (index, file) in pendingBundle.value!.assets.indexed) ...[
            const SizedBox(height: 8),
            Text(file.name, style: AppText.uiBody),
            button('Save original ${index + 1}', () async {
              await saveBytesFile(
                fileName: file.name,
                bytes: file.bytes,
                extensions: [file.name.split('.').last.toLowerCase()],
              );
            }),
          ],
        ],
        if (pending.value != null) ...[
          Text(
            'Restore ${pending.value!.slots.length} User slots: ${pending.value!.slots.keys.join(', ')}',
            style: AppText.uiBody,
          ),
          const SizedBox(height: 8),
          button(
            'Back up current slots & restore',
            () async {
              await restoreUserArchive(ref, pending.value!);
              pending.value = null;
            },
            enabled: connected && stockWrites && !dirty,
            accent: true,
          ),
        ],
      ]);
    }
    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 720,
        isScrollable: false,
        child: SizedBox(
          height: math.min(610, MediaQuery.sizeOf(context).height - 100),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('Preset Manager', style: AppText.uiTitle),
                  ),
                  const Text('TEST 1.0.0', style: AppText.uiHint),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tab.value == 'Recovery' ? 'Recovery' : 'Hardware presets',
                style: AppText.uiLabel,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  controller: scrollController,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: scrollController,
                    padding: const EdgeInsets.only(right: 12),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: sections,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Tooltip(
                message: message.value ?? readError ?? status ?? '',
                child: Text(
                  message.value ??
                      readError ??
                      (busy.value
                          ? status ?? 'Working…'
                          : 'Hardware writes are complete only after readback verification.'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.uiHint.copyWith(
                    color: failed.value || readError != null
                        ? Palette.error
                        : Palette.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SonicIconButton(
                    icon: tab.value == 'Recovery'
                        ? Icons.arrow_back
                        : Icons.restore_page_outlined,
                    label: tab.value == 'Recovery'
                        ? 'Back to Hardware'
                        : 'Recovery / Restore',
                    onPressed: busy.value
                        ? null
                        : () {
                            tab.value = tab.value == 'Recovery'
                                ? 'Hardware'
                                : 'Recovery';
                            if (scrollController.hasClients) {
                              scrollController.jumpTo(0);
                            }
                          },
                  ),
                  const Spacer(),
                  SonicButton(
                    label: busy.value ? 'Working…' : 'Close',
                    onPressed: busy.value ? null : () => Navigator.pop(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
