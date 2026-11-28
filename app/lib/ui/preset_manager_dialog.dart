import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart' show Tooltip, Scrollbar, Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_archive.dart';
import '../model/preset_ref.dart';
import '../model/preset_setlist.dart';
import '../state/device_providers.dart';
import '../state/file_download.dart';
import '../state/preset_io.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../state/preset_storage.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';

Future<void> showPresetManager(BuildContext context) => showSonicDialog<void>(
  context: context,
  builder: (_) => const PresetManagerDialog(),
);

class PresetManagerDialog extends HookConsumerWidget {
  const PresetManagerDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState('Hardware');
    final scrollController = useScrollController();
    final busy = useState(false);
    final revision = useState(0);
    final message = useState<String?>(null);
    final target = useState(11);
    final hardwareAction = useState<({int slot, bool clear})?>(null);
    final failed = useState(false);
    final pending = useState<PresetArchive?>(null);
    final setlistText = useTextEditingController(
      text: ref.read(activeSetlistProvider).join(','),
    );
    final storageAsync = ref.watch(presetStorageProvider);
    final status = ref.watch(presetLoadStatusProvider);
    final connected = ref.watch(connectionStateProvider);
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
          'Save / Save As write the current edits to a hardware User slot. Software Library stores a separate local copy.',
          style: AppText.uiHint,
        ),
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
                      !busy.value && connected && current != null && !dirty
                      ? () => run(() => importPreset(ref))
                      : null,
                ),
                SonicIconButton(
                  icon: Icons.file_download_outlined,
                  caption: 'Export',
                  label: 'Export current edits as a preset JSON file',
                  onPressed: !busy.value && connected && current != null
                      ? () => run(() => exportPreset(ref))
                      : null,
                ),
                SonicIconButton(
                  icon: Icons.inventory_2_outlined,
                  caption: 'Backup',
                  label: 'Back up all 50 User slots to a recovery file',
                  onPressed: !busy.value && connected && !dirty
                      ? () => run(
                          () => exportUserSlots(
                            ref,
                            List.generate(50, (i) => i + 1),
                          ),
                        )
                      : null,
                ),
                SonicIconButton(
                  icon: Icons.playlist_add_check_outlined,
                  caption: 'Setlist',
                  label: 'Export active setlist with its preset data',
                  onPressed: !busy.value && connected && !dirty
                      ? () => run(
                          () => exportUserSlots(
                            ref,
                            ref.read(activeSetlistProvider),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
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
              enabled: connected && !dirty && current != null,
            ),
            button(
              'Initialize ${PresetRef(.user, target.value).label}',
              () async {
                hardwareAction.value = (slot: target.value, clear: true);
              },
              enabled: connected && !dirty,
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
                enabled: connected && !dirty,
                accent: true,
              ),
              button('Cancel replacement', () async {
                hardwareAction.value = null;
              }),
            ],
          ),
        ],
        const SizedBox(height: 14),
        const Text(
          'User preset backups contain parameters, chain order, names and footswitch assignments. Custom IR/NAM audio binaries and firmware are not embedded. Keep those original files separately.',
          style: AppText.uiHint,
        ),
      ]);
    } else if (tab.value == 'Library') {
      final library = (stored?['library'] as List?) ?? const [];
      sections.addAll([
        const Text(
          'Software Library · stored on this computer/browser',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            button(
              'Save current sound',
              () => saveCurrentToLibrary(ref),
              enabled: connected && current != null,
            ),
            button('Batch import JSON', () => importLibraryFiles(ref)),
            button(
              'Export Library',
              () => exportLibrary(storageAsync.value!),
              enabled: storageAsync.hasValue && library.isNotEmpty,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (library.isEmpty)
          const Text(
            'Import presets or save the current sound to build your library. This does not write hardware.',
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
    } else if (tab.value == 'Recovery') {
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
          pending.value = await chooseArchiveFile();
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
                button('Save draft to Library', () async {
                  await storageAsync.value!.addLibrary(
                    (entry.value as Map).cast<String, dynamic>(),
                  );
                  ref.read(presetLoadStatusProvider.notifier).state =
                      'Draft copied to Software Library; hardware unchanged';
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
            enabled: connected && !dirty,
            accent: true,
          ),
        ],
      ]);
    } else if (tab.value == 'Setlist') {
      sections.addAll([
        Text(
          ref.watch(useSetlistProvider)
              ? (connected
                    ? 'Loop enabled · app connected'
                    : 'Loop ready · connect your device to activate')
              : 'Loop disabled · save a range below to enable',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        const Text(
          'Enter User slots in performance order (1-10 or 1,3,7). Next / Previous wrap within this list. Pocket Manager checks the physical slot and redirects steps while connected. A brief unwanted slot may sound before redirection. Physical looping requires device testing. Standalone navigation and Pocket Control programming are unchanged.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 8),
        SonicField(controller: setlistText, hintText: '1-10'),
        const SizedBox(height: 8),
        button(
          ref.watch(useSetlistProvider)
              ? 'Update loop range'
              : 'Enable setlist loop',
          () async {
            final slots = parsePresetSetlist(setlistText.text);
            await (await ref.read(
              presetStorageProvider.future,
            )).setSetlist(slots);
            ref.read(activeSetlistProvider.notifier).state = slots;
            ref.read(useSetlistProvider.notifier).state = true;
            ref.read(presetLoadStatusProvider.notifier).state =
                'Loop enabled. Keep Pocket Manager open and connected. Hiding slots only changes the browser.';
          },
          accent: true,
        ),
        const SizedBox(height: 10),
        if (ref.watch(useSetlistProvider)) ...[
          button('Disable looping', () async {
            await (await ref.read(
              presetStorageProvider.future,
            )).update((s) => s['useSetlist'] = false);
            ref.read(useSetlistProvider.notifier).state = false;
            ref.read(presetLoadStatusProvider.notifier).state =
                'Loop disabled. Hardware navigation unchanged.';
          }),
          const SizedBox(height: 10),
        ],
        button(
          ref.watch(hideUnusedPresetsProvider)
              ? 'Show all User slots'
              : 'Hide unused slots in browser',
          () async {
            ref.read(hideUnusedPresetsProvider.notifier).state = !ref.read(
              hideUnusedPresetsProvider,
            );
          },
        ),
        const SizedBox(height: 8),
        const Text(
          'Hide changes the browser list only. Enable setlist loop above to redirect physical steps while this app stays connected.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 16),
        const Text(
          'Pocket Control · configuration protocol not verified',
          style: AppText.uiLabel,
        ),
        const SizedBox(height: 8),
        const Text(
          'Officially documented: four programmable switches, PC/CC/Note messages and standalone host operation. Pocket Manager does not yet read/write its configurations. Range-limited standalone Next/Previous, bypass and tap mappings require device-specific protocol captures; no unsupported configuration commands are sent.',
          style: AppText.uiBody,
        ),
      ]);
    }
    if (tab.value == 'Credits') {
      sections.addAll([
        const Text(
          'Pocket Manager · KJH Productions · TEST',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 12),
        const Text(
          'Independent work in progress based on SonicMaster. Original copyright © 2026 Andrii Klaptsov (Skyggedans), MIT License. The complete license and copyright notices remain included in the source distribution.',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 12),
        button('Copy SonicMaster source link', () async {
          await Clipboard.setData(
            const ClipboardData(
              text: 'https://github.com/Skyggedans/SonicMaster',
            ),
          );
          ref.read(presetLoadStatusProvider.notifier).state =
              'SonicMaster repository link copied';
        }),
        const SizedBox(height: 12),
        const Text(
          'PocketEdit by suckyble informed the workflow research. Its code and graphic assets are not bundled: no explicit source license was found during this review.',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        button('Copy PocketEdit reference link', () async {
          await Clipboard.setData(
            const ClipboardData(text: 'https://github.com/suckyble/PocketEdit'),
          );
          ref.read(presetLoadStatusProvider.notifier).state =
              'PocketEdit reference link copied';
        }),
        const SizedBox(height: 12),
        const Text(
          'Added by KJH Productions: guarded hardware slot transactions, recovery journals, separate Software Library, setlists, insertion drag handles and inline rename. Test build: slot moves have user-reported success. Rename and physical setlist looping still require Pocket Master 1.3.3 testing. This is not an official SONICAKE application.',
          style: AppText.uiHint,
        ),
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
              Row(
                children: [
                  for (final item in const [
                    (name: 'Hardware', icon: Icons.memory_outlined),
                    (name: 'Library', icon: Icons.folder_outlined),
                    (name: 'Recovery', icon: Icons.restore_page_outlined),
                    (name: 'Setlist', icon: Icons.playlist_play_outlined),
                    (name: 'Credits', icon: Icons.info_outline),
                  ]) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: tab.value == item.name
                            ? Palette.accent.withValues(alpha: 0.1)
                            : null,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tab.value == item.name
                              ? Palette.accent
                              : const Color(0x00000000),
                        ),
                      ),
                      child: SonicIconButton(
                        icon: item.icon,
                        label: item.name,
                        color: tab.value == item.name
                            ? Palette.accent
                            : Palette.textMuted,
                        onPressed: busy.value
                            ? null
                            : () {
                                tab.value = item.name;
                                if (scrollController.hasClients) {
                                  scrollController.jumpTo(0);
                                }
                              },
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Text(tab.value, style: AppText.uiLabel.copyWith(fontSize: 16)),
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
              Align(
                alignment: Alignment.centerRight,
                child: SonicButton(
                  label: busy.value ? 'Working…' : 'Close',
                  onPressed: busy.value ? null : () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
