import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/clone_capture.dart';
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
import '../theme/app_colors.dart';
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
    final openedBanks = useState<Set<String>>({});
    final selectedSlots = useState<Map<String, int>>({});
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
      Color? tint,
    }) => SonicButton(
      label: label,
      tint: tint,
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

    void updateBank(CfwAssetBank bank, List<CfwAssetSlot> slots) {
      hardware[bank] = slots;
      final namesNotifier = ref.read(userNamesProvider.notifier);
      final updated = {...namesNotifier.state};
      for (final slot in slots) {
        final id = switch (bank) {
          CfwAssetBank.ir => (slot.slot <= 5 ? 415 : 416) + slot.slot,
          CfwAssetBank.clone => 900 + slot.slot,
        };
        if (slot.occupied && slot.name.isNotEmpty) {
          updated[id] = slot.name;
        } else {
          updated.remove(id);
        }
      }
      namesNotifier.state = Map.unmodifiable(updated);
    }

    Future<void> readBank(CfwAssetBank bank) async {
      checkConnection();
      hardware.remove(bank);
      onStatus('Reading hardware slots…');
      final busy = ref.read(presetLoadingProvider.notifier)..state = true;
      try {
        final result = await service.readCfwAssetSlots(bank);
        checkConnection();
        updateBank(bank, result);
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
      final edit = await showSonicDialog<({String name, double trimDb})>(
        context: context,
        builder: (_) => _AssetNameDialog(
          label: '$label ${slot.slot.toString().padLeft(2, '0')}',
          slot: slot,
          tint: bank == CfwAssetBank.ir ? Palette.ir : Palette.clone,
          file: file,
          capture: bank == CfwAssetBank.clone && file != null
              ? CloneCapture.fromAsset(file)
              : null,
        ),
      );
      if (edit == null || !context.mounted) return;
      final (:name, :trimDb) = edit;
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
          } else {
            final cloneBytes = file.name.toLowerCase().endsWith('.nam')
                ? CloCodec.encode(
                    await const CloGenerator().fromNam(utf8.decode(bytes)),
                    arrayBTaps: CloCodec.uploadArrayBTaps,
                  )
                : bytes;
            audio = CfwAssetFrames.clonePayload(cloneBytes, trimDb: trimDb);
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
        updateBank(bank, result);
        onStatus('$label ${slot.slot} · $name verified on pedal.');
      } finally {
        busy.state = false;
      }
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
      onStatus(
        'Added ${merged.length - existing.length} originals. Existing slot copies were kept.',
      );
    }

    Widget bankColumn(String bank, {required bool expanded}) {
      final kind = bank == 'IR' ? CfwAssetBank.ir : CfwAssetBank.clone;
      final tint = kind == CfwAssetBank.ir ? Palette.ir : Palette.clone;
      Widget bankAction(
        String label,
        Future<void> Function() task, {
        bool enabled = true,
      }) => action(label, task, enabled: enabled, tint: tint);
      final hardwareSlots = cfwReady ? hardware[kind] : null;
      final baseEffectId = kind == CfwAssetBank.ir ? 415 : 900;

      String slotLabel(int slot) {
        final name = hardwareSlots != null
            ? _hardwareName(hardwareSlots[slot - 1])
            : (stock && connected ? names[baseEffectId + slot] : null) ??
                  'Name unavailable';
        return '$bank ${slot.toString().padLeft(2, '0')} · $name';
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SonicButton(
            label: '$bank · $slots',
            tint: tint,
            height: 36,
            isAccent: openedBanks.value.contains(bank),
            onPressed: disabled
                ? null
                : () {
                    final next = {...openedBanks.value};
                    if (!next.add(bank) && !expanded) {
                      next.remove(bank);
                    }
                    openedBanks.value = next;
                    if (next.contains(bank) &&
                        cfwReady &&
                        hardwareSlots == null) {
                      run(() => readBank(kind));
                    }
                  },
          ),
          if (expanded || openedBanks.value.contains(bank)) ...[
            const SizedBox(height: 8),
            if (cfwReady) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: bankAction(
                  hardwareSlots == null
                      ? 'Read from pedal'
                      : 'Refresh hardware slots',
                  () => readBank(kind),
                ),
              ),
              const SizedBox(height: 8),
            ],
            for (var n = 1; n <= slots; n++) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SonicButton(
                  label: slotLabel(n),
                  tint: tint,
                  isAccent: selectedSlots.value[bank] == n,
                  height: 48,
                  maxLabelLines: 2,
                  onPressed: disabled
                      ? null
                      : () {
                          final next = {...selectedSlots.value};
                          if (next[bank] == n) {
                            next.remove(bank);
                          } else {
                            next[bank] = n;
                          }
                          selectedSlots.value = next;
                        },
                ),
              ),
              if (selectedSlots.value[bank] == n) ...[
                if (hardwareSlots != null) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      bankAction(
                        'Upload file',
                        () => writeSlot(
                          bank,
                          kind,
                          hardwareSlots[n - 1],
                          upload: true,
                        ),
                      ),
                      if (library[assetSlotKey(bank, n)] case final original?)
                        bankAction(
                          'Upload original',
                          () => writeSlot(
                            bank,
                            kind,
                            hardwareSlots[n - 1],
                            upload: true,
                            original: original,
                          ),
                        ),
                      bankAction(
                        'Rename on pedal',
                        () => writeSlot(bank, kind, hardwareSlots[n - 1]),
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
                    bankAction(
                      library.containsKey(assetSlotKey(bank, n))
                          ? 'Replace original'
                          : 'Add original',
                      () => addOriginal(bank, n),
                    ),
                    if (library[assetSlotKey(bank, n)]
                        case final original?) ...[
                      bankAction('Download original', () async {
                        await saveBytesFile(
                          fileName: original.name,
                          bytes: original.bytes,
                          extensions: [
                            original.name.split('.').last.toLowerCase(),
                          ],
                        );
                      }),
                      bankAction('Remove original', () async {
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
        ],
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
                      ? 'Choose a bank to read the pedal.'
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
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 488;
              final ir = bankColumn('IR', expanded: wide);
              final clone = bankColumn('Clone', expanded: wide);
              return wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: ir),
                        const SizedBox(width: 12),
                        Expanded(child: clone),
                      ],
                    )
                  : Column(children: [ir, const SizedBox(height: 8), clone]);
            },
          ),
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
    required this.tint,
    required this.file,
    required this.capture,
  });

  final String label;
  final CfwAssetSlot slot;
  final Color tint;
  final BundleAsset? file;
  final CloneCapture? capture;

  @override
  Widget build(BuildContext context) {
    final asset = file;
    final capture = this.capture;
    final headroom = useState(false);
    final boost = useState(0);
    final trimDb = headroom.value ? -8.0 + boost.value : 0.0;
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
        Navigator.pop(context, (name: submitted, trimDb: trimDb));
      }
    }

    Widget choices<T>(
      T selected,
      List<SonicItem<T>> options,
      ValueChanged<T> onChanged,
    ) => Row(
      spacing: 6,
      children: [
        for (final option in options)
          Expanded(
            child: Semantics(
              selected: selected == option.value,
              child: SonicButton(
                label: option.label,
                tint: tint,
                height: 36,
                minWidth: 0,
                isAccent: selected == option.value,
                onPressed: () => onChanged(option.value),
              ),
            ),
          ),
      ],
    );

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
                  Text(
                    '$verb $label',
                    style: AppText.dialogTitle.copyWith(color: tint),
                  ),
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
                  if (capture != null) ...[
                    const SizedBox(height: 12),
                    Text(capture.label, style: AppText.uiLabel),
                    const SizedBox(height: 4),
                    Text(capture.advice, style: AppText.uiHint),
                    const SizedBox(height: 12),
                    const Text('Clone output', style: AppText.uiLabel),
                    const SizedBox(height: 6),
                    choices<bool>(headroom.value, const [
                      (value: false, label: 'As imported'),
                      (value: true, label: '−8 dB'),
                    ], (value) => headroom.value = value),
                    if (headroom.value) ...[
                      const SizedBox(height: 8),
                      const Text('Optional boost', style: AppText.uiLabel),
                      const SizedBox(height: 6),
                      choices<int>(boost.value, const [
                        (value: 0, label: 'Off'),
                        (value: 3, label: '+3 dB'),
                        (value: 6, label: '+6 dB'),
                      ], (value) => boost.value = value),
                      const SizedBox(height: 4),
                      Text(
                        'Net trim · −${(-trimDb).toInt()} dB',
                        style: AppText.uiHint,
                      ),
                    ],
                    const SizedBox(height: 6),
                    const Text(
                      'Use Smart Gain after loading the Clone to measure preset loudness.',
                      style: AppText.uiHint,
                    ),
                  ],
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
                tint: tint,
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
