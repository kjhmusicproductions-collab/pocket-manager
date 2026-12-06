import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/preset_bundle.dart';
import '../state/asset_library.dart';
import '../state/device_providers.dart';
import '../state/external_links.dart';
import '../state/file_download.dart';
import '../state/names_providers.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'user_ir_actions.dart';
import 'user_profile_actions.dart';

class AssetManager extends HookConsumerWidget {
  const AssetManager({super.key, required this.locked});
  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedBank = useState<String?>(null);
    final selectedSlot = useState<int?>(null);
    final status = useState<String?>(null);
    final working = useState(false);
    final firmware = ref.watch(firmwareProfileProvider);
    final connected = ref.watch(connectionStateProvider);
    final loading = ref.watch(presetLoadingProvider);
    final names = ref.watch(userNamesProvider);
    final library = ref.watch(assetLibraryProvider);
    final stock = firmware == FirmwareProfile.stock133;
    final cfw = firmware == FirmwareProfile.pocketMasterCfw;
    final slots = stock ? 5 : 10;
    final disabled = locked || working.value || loading;

    Future<void> run(Future<void> Function() action) async {
      working.value = true;
      try {
        status.value = null;
        await action();
      } catch (error) {
        if (context.mounted) status.value = '$error';
      } finally {
        if (context.mounted) working.value = false;
      }
    }

    Widget action(
      String label,
      Future<void> Function() task, {
      bool enabled = true,
    }) => SonicButton(
      label: label,
      height: 36,
      onPressed: disabled || !enabled ? null : () => run(task),
    );

    Future<void> addOriginal(String bank, int slot) async {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: bank == 'IR' ? ['wav'] : ['nam', 'clo'],
        withData: true,
      );
      final file = picked?.files.single;
      if (file == null || !context.mounted) return;
      if (file.bytes == null) {
        throw const FormatException('Could not open file');
      }
      final next = {
        ...ref.read(assetLibraryProvider),
        assetSlotKey(bank, slot): BundleAsset(
          name: file.name,
          bytes: file.bytes!,
        ),
      };
      validateAssetLibrary(next);
      ref.read(assetLibraryProvider.notifier).state = Map.unmodifiable(next);
      status.value = 'Original added to the local library.';
    }

    Future<void> importLibrary() async {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (picked == null || !context.mounted) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null) throw const FormatException('Could not open library');
      final imports = decodeAssetLibrary(bytes);
      final existing = ref.read(assetLibraryProvider);
      final merged = {...imports, ...existing};
      validateAssetLibrary(merged);
      ref.read(assetLibraryProvider.notifier).state = Map.unmodifiable(merged);
      status.value =
          'Added ${merged.length - existing.length} originals. Existing slot copies were kept.';
    }

    return SonicSurface(
      radius: 12,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('IR & Clone slots', style: AppText.uiLabel),
          const SizedBox(height: 6),
          Text(
            cfw
                ? 'Manage originals here. Hardware names and uploads use the CFW editor.'
                : stock
                ? 'Manage original files or update a connected hardware slot.'
                : 'Keep originals here. Confirm firmware for hardware actions.',
            style: AppText.uiHint,
          ),
          const SizedBox(height: 6),
          const Text(
            'Originals stay in this session. Export the library to keep them.',
            style: AppText.uiHint,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final bank in ['IR', 'Clone'])
                SonicButton(
                  label: '$bank · $slots',
                  height: 36,
                  isAccent: selectedBank.value == bank,
                  onPressed: disabled
                      ? null
                      : () {
                          selectedBank.value = selectedBank.value == bank
                              ? null
                              : bank;
                          selectedSlot.value = null;
                        },
                ),
              action('Import library', importLibrary),
              action('Export library', () async {
                await saveBytesFile(
                  fileName: 'pocket-manager-assets.json',
                  bytes: encodeAssetLibrary(library),
                  extensions: ['json'],
                );
              }, enabled: library.isNotEmpty),
            ],
          ),
          if (selectedBank.value case final bank?) ...[
            const SizedBox(height: 10),
            for (var n = 1; n <= slots; n++) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SonicButton(
                  label:
                      '$bank ${n.toString().padLeft(2, '0')} · ${(stock && connected ? names[(bank == 'IR' ? 415 : 900) + n] : null) ?? 'Name unavailable'}',
                  height: 38,
                  onPressed: disabled
                      ? null
                      : () {
                          selectedSlot.value = selectedSlot.value == n
                              ? null
                              : n;
                        },
                ),
              ),
              if (selectedSlot.value == n) ...[
                Text(
                  library[assetSlotKey(bank, n)]?.name ?? 'No local original',
                  style: AppText.uiHint,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    action(
                      library.containsKey(assetSlotKey(bank, n))
                          ? 'Replace original'
                          : 'Add original',
                      () => addOriginal(bank, n),
                    ),
                    if (library[assetSlotKey(bank, n)]
                        case final original?) ...[
                      action('Download original', () async {
                        await saveBytesFile(
                          fileName: original.name,
                          bytes: original.bytes,
                          extensions: [
                            original.name.split('.').last.toLowerCase(),
                          ],
                        );
                      }),
                      action('Remove original', () async {
                        final key = assetSlotKey(bank, n);
                        final next = Map<String, BundleAsset>.of(
                          ref.read(assetLibraryProvider),
                        )..remove(key);
                        ref.read(assetLibraryProvider.notifier).state =
                            Map.unmodifiable(next);
                        status.value = 'Local copy removed.';
                      }),
                    ],
                  ],
                ),
                if (stock && connected)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: bank == 'IR'
                        ? UserIrActions(
                            slot: n - 1,
                            currentName: names[415 + n] ?? 'User IR $n',
                            isEnabled: !disabled,
                            confirmLoad: true,
                          )
                        : UserProfileActions(
                            slot: n - 1,
                            currentName: names[900 + n] ?? 'User Profile $n',
                            isEnabled: !disabled,
                            confirmLoad: true,
                          ),
                  ),
                const SizedBox(height: 8),
              ],
            ],
          ],
          if (status.value case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(message, style: AppText.uiHint),
              ),
            ),
          ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SonicButton(
                  label: 'Browse TONE3000 ↗',
                  height: 36,
                  onPressed: !kIsWeb || disabled
                      ? null
                      : () => openExternalPage('https://www.tone3000.com/'),
                ),
                if (cfw)
                  SonicButton(
                    label: connected
                        ? 'Disconnect to open CFW editor'
                        : 'Open CFW editor ↗',
                    height: 36,
                    onPressed: !kIsWeb || connected
                        ? null
                        : () => openExternalPage(
                            'https://pocketmaster-cfw.guitar-training-generator.com/app/',
                          ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
