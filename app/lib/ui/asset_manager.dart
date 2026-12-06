import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/preset_bundle.dart';
import '../protocol/cfw_asset_frames.dart';
import '../protocol/clo_codec.dart';
import '../protocol/clo_generator.dart';
import '../protocol/wav_ir.dart';
import '../state/asset_library.dart';
import '../state/device_providers.dart';
import '../state/external_links.dart';
import '../state/file_download.dart';
import '../state/names_providers.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';
import 'user_ir_actions.dart';
import 'user_profile_actions.dart';

class AssetManager extends HookConsumerWidget {
  const AssetManager({super.key, required this.locked, required this.onStatus});
  final bool locked;
  final void Function(String? message, {bool isError}) onStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedBank = useState<String?>(null);
    final selectedSlot = useState<int?>(null);
    final working = useState(false);
    final firmware = ref.watch(firmwareProfileProvider);
    final connected = ref.watch(connectionStateProvider);
    final loading = ref.watch(presetLoadingProvider);
    final names = ref.watch(userNamesProvider);
    final library = ref.watch(assetLibraryProvider);
    final stock = firmware == FirmwareProfile.stock133;
    final cfw = firmware == FirmwareProfile.pocketMasterCfw;
    final service = ref.watch(deviceServiceProvider);
    final epoch = service.connectionEpoch;
    final cfwReady = ref.watch(cfw115SessionProvider);
    final hardware = useMemoized(() => <CfwAssetBank, List<CfwAssetSlot>>{}, [
      service,
      epoch,
      cfwReady,
    ]);
    final slots = stock ? 5 : CfwAssetFrames.slotCount;
    final disabled = locked || working.value || loading;

    Future<void> run(Future<void> Function() action) async {
      if (working.value || ref.read(presetLoadingProvider)) return;
      working.value = true;
      try {
        onStatus(null);
        await action();
      } catch (error) {
        if (context.mounted) {
          final message = switch (error) {
            StateError(:final message) => message,
            FormatException(:final message) => message,
            _ => '$error',
          };
          onStatus(message, isError: true);
        }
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

    bool sameConnection() =>
        context.mounted &&
        identical(ref.read(deviceServiceProvider), service) &&
        service.connectionEpoch == epoch &&
        ref.read(cfw115SessionProvider);

    void checkConnection() {
      if (!sameConnection()) {
        throw StateError(
          'Connection or firmware selection changed. Refresh slots.',
        );
      }
    }

    Future<void> readBank(CfwAssetBank bank) async {
      checkConnection();
      hardware.remove(bank);
      onStatus('Reading hardware slots…');
      final busy = ref.read(presetLoadingProvider.notifier)..state = true;
      try {
        final result = await service.readCfwAssetSlots(bank);
        checkConnection();
        hardware[bank] = result;
        onStatus('Read ${result.length} hardware slots.');
      } finally {
        busy.state = false;
      }
    }

    Future<BundleAsset?> pickOriginal(String bank) async {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: bank == 'IR' ? ['wav'] : ['nam', 'clo'],
        withData: true,
      );
      final file = picked?.files.single;
      if (file == null || !context.mounted) return null;
      if (file.bytes == null) {
        throw const FormatException('Could not open file');
      }
      return BundleAsset(name: file.name, bytes: file.bytes!);
    }

    Future<void> addOriginal(String bank, int slot) async {
      final original = await pickOriginal(bank);
      if (original == null || !context.mounted) return;
      final next = {
        ...ref.read(assetLibraryProvider),
        assetSlotKey(bank, slot): original,
      };
      validateAssetLibrary(next);
      ref.read(assetLibraryProvider.notifier).state = Map.unmodifiable(next);
      onStatus('Original added to the local library.');
    }

    Future<void> writeSlot(
      String label,
      CfwAssetBank bank,
      CfwAssetSlot slot, {
      bool upload = false,
      BundleAsset? original,
    }) async {
      checkConnection();
      final file = upload ? original ?? await pickOriginal(label) : null;
      if (!context.mounted || (upload && file == null)) return;
      final name = await showSonicDialog<String>(
        context: context,
        builder: (_) => _AssetNameDialog(
          label: '$label ${slot.slot.toString().padLeft(2, '0')}',
          slot: slot,
          file: file,
        ),
      );
      if (name == null || !context.mounted) return;
      checkConnection();
      if (ref.read(presetLoadingProvider)) {
        throw StateError('Another hardware operation is in progress.');
      }
      final busy = ref.read(presetLoadingProvider.notifier)..state = true;
      try {
        Uint8List? audio;
        if (file != null) {
          onStatus('Preparing ${file.name}…');
          final bytes = file.bytes;
          if (bank == CfwAssetBank.ir) {
            audio = CfwAssetFrames.irPayload(WavIr.toDeviceSamples(bytes));
          } else if (file.name.toLowerCase().endsWith('.nam')) {
            final profile = await const CloGenerator().fromNam(
              utf8.decode(bytes),
            );
            audio = CloCodec.encode(
              profile,
              arrayBTaps: CloCodec.uploadArrayBTaps,
            );
          } else {
            audio = CfwAssetFrames.clonePayload(bytes);
          }
        }
        checkConnection();
        hardware.remove(bank);
        final result = await service.writeCfwAsset(
          bank: bank,
          expected: slot,
          name: name,
          audio: audio,
          onProgress: (message) {
            if (sameConnection()) onStatus(message);
          },
        );
        checkConnection();
        hardware[bank] = result;
        onStatus('$label ${slot.slot} · $name verified on pedal.');
      } finally {
        busy.state = false;
      }
    }

    final bank = selectedBank.value;
    final cfwBank = bank == 'IR' ? CfwAssetBank.ir : CfwAssetBank.clone;
    final hardwareSlots = cfwReady ? hardware[cfwBank] : null;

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
      onStatus(
        'Added ${merged.length - existing.length} originals. Existing slot copies were kept.',
      );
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
                ? cfwReady
                      ? 'CFW 1.1.5 · Choose a bank to read the pedal.'
                      : 'Connect and confirm Pocket Master CFW 1.1.5 for hardware tools.'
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
                          final next = selectedBank.value == bank ? null : bank;
                          selectedBank.value = next;
                          selectedSlot.value = null;
                          if (next != null && cfwReady) {
                            final kind = next == 'IR'
                                ? CfwAssetBank.ir
                                : CfwAssetBank.clone;
                            run(() => readBank(kind));
                          }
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
          if (bank != null) ...[
            const SizedBox(height: 10),
            if (cfwReady)
              Align(
                alignment: Alignment.centerLeft,
                child: action(
                  'Refresh hardware slots',
                  () => readBank(cfwBank),
                ),
              ),
            if (cfwReady) const SizedBox(height: 8),
            for (var n = 1; n <= slots; n++) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SonicButton(
                  label:
                      '$bank ${n.toString().padLeft(2, '0')} · ${hardwareSlots == null ? (stock && connected ? names[(bank == 'IR' ? 415 : 900) + n] : null) ?? 'Name unavailable' : _hardwareName(hardwareSlots[n - 1])}',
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
                if (hardwareSlots != null) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      action(
                        'Upload file',
                        () => writeSlot(
                          bank,
                          cfwBank,
                          hardwareSlots[n - 1],
                          upload: true,
                        ),
                      ),
                      if (library[assetSlotKey(bank, n)] case final original?)
                        action(
                          'Upload original',
                          () => writeSlot(
                            bank,
                            cfwBank,
                            hardwareSlots[n - 1],
                            upload: true,
                            original: original,
                          ),
                        ),
                      action(
                        'Rename on pedal',
                        () => writeSlot(bank, cfwBank, hardwareSlots[n - 1]),
                        enabled: hardwareSlots[n - 1].occupied,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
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
                        onStatus('Local copy removed.');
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
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SonicButton(
              label: 'Browse TONE3000 ↗',
              height: 36,
              onPressed: !kIsWeb || disabled
                  ? null
                  : () => openExternalPage('https://www.tone3000.com/'),
            ),
          ),
        ],
      ),
    );
  }
}

String _hardwareName(CfwAssetSlot slot) => !slot.occupied
    ? 'Empty'
    : slot.name.isEmpty
    ? 'Unnamed'
    : slot.name;

class _AssetNameDialog extends HookWidget {
  const _AssetNameDialog({
    required this.label,
    required this.slot,
    required this.file,
  });

  final String label;
  final CfwAssetSlot slot;
  final BundleAsset? file;

  @override
  Widget build(BuildContext context) {
    final asset = file;
    final stem = asset?.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    final suggested = stem?.replaceAll(RegExp(r'[^ -~]|["`]'), '').trim();
    final initial = suggested == null
        ? slot.name
        : String.fromCharCodes(
            suggested.codeUnits.take(CfwAssetFrames.nameLimit),
          );
    final controller = useTextEditingController(text: initial);
    final name = useValueListenable(controller).text.trim();
    final valid = CfwAssetFrames.validName(name);
    final verb = asset == null
        ? 'Rename'
        : slot.occupied
        ? 'Overwrite'
        : 'Upload';

    void submit() {
      final submitted = controller.text.trim();
      if (CfwAssetFrames.validName(submitted)) {
        Navigator.pop(context, submitted);
      }
    }

    return SonicDialog(
      maxWidth: 440,
      isScrollable: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('$verb $label', style: AppText.dialogTitle),
                  if (asset != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      slot.occupied
                          ? '${asset.name} will replace “${_hardwareName(slot)}”. Keep a copy of the sound you are replacing.'
                          : 'Upload ${asset.name} to this empty slot.',
                      style: AppText.dialogBody,
                    ),
                  ],
                  const SizedBox(height: 8),
                  SonicField(
                    controller: controller,
                    autofocus: true,
                    maxLength: CfwAssetFrames.nameLimit,
                    hintText: 'Slot name',
                    onSubmitted: (_) => submit(),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '1–30 ASCII characters. Avoid double quotes and backticks.',
                    style: AppText.uiHint,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              SonicButton(
                label: 'Cancel',
                onPressed: () => Navigator.pop(context),
              ),
              SonicButton(
                label: verb,
                isAccent: true,
                onPressed: valid ? submit : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
