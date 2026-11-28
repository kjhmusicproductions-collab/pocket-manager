import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_archive.dart';
import '../model/preset_bundle.dart';
import '../state/device_providers.dart';
import '../state/file_download.dart';
import '../state/original_assets.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

Future<void> showPresetBackupDialog(BuildContext context) =>
    showSonicDialog<void>(
      context: context,
      builder: (_) => const PresetBackupDialog(),
    );

class PresetBackupDialog extends HookConsumerWidget {
  const PresetBackupDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = useState(ref.read(originalAssetsProvider).values.toList());
    final archive = useState<PresetArchive?>(null);
    final busy = useState(false);
    final message = useState<String?>(null);
    final source = useMemoized(() => ref.read(deviceServiceProvider));
    final epoch = useMemoized(() => source.connectionEpoch);
    Future<void> run(Future<void> Function() action) async {
      busy.value = true;
      try {
        await action();
      } catch (e) {
        message.value = '$e';
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 680,
        isScrollable: false,
        child: SizedBox(
          height: math.min(570, MediaQuery.sizeOf(context).height - 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Backup User presets', style: AppText.uiTitle),
              const SizedBox(height: 8),
              const Text(
                'All 50 User slots and your original IR/NAM files, together in one checksummed backup.',
                style: AppText.uiBody,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'The verified protocol reads preset settings and asset names, not the original audio files. Add originals below; missing referenced files are listed in the backup. Files uploaded during this connection are included automatically.',
                        style: AppText.uiHint,
                      ),
                      const SizedBox(height: 12),
                      SonicButton(
                        label: 'Add original IR / NAM / CLO files',
                        onPressed: busy.value
                            ? null
                            : () => run(() async {
                                final picked = await FilePicker.platform
                                    .pickFiles(
                                      type: FileType.custom,
                                      allowedExtensions: ['wav', 'nam', 'clo'],
                                      withData: true,
                                      allowMultiple: true,
                                    );
                                if (picked == null) return;
                                final added = [
                                  for (final f in picked.files)
                                    if (f.bytes != null)
                                      BundleAsset(
                                        name: f.name,
                                        bytes: f.bytes!,
                                      ),
                                ];
                                if (files.value.length + added.length > 32) {
                                  throw const FormatException(
                                    'Maximum 32 original files',
                                  );
                                }
                                if ([...files.value, ...added].fold<int>(
                                      0,
                                      (sum, f) => sum + f.bytes.length,
                                    ) >
                                    64 * 1024 * 1024) {
                                  throw const FormatException(
                                    'Maximum 64 MB of original files',
                                  );
                                }
                                if (!context.mounted) return;
                                files.value = [...files.value, ...added];
                              }),
                      ),
                      const SizedBox(height: 12),
                      for (final (index, file) in files.value.indexed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      file.name,
                                      style: AppText.uiLabel,
                                    ),
                                  ),
                                  SonicIconButton(
                                    icon: Icons.close,
                                    label: 'Remove ${file.name}',
                                    onPressed: busy.value
                                        ? null
                                        : () =>
                                              files.value = [...files.value]
                                                ..removeAt(index),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              SonicDropdown<int>(
                                value: file.effectId ?? 0,
                                isEnabled: !busy.value,
                                items: [
                                  (
                                    value: 0,
                                    label:
                                        'Original file · choose a slot to match',
                                  ),
                                  for (final id in List.generate(
                                    5,
                                    (i) =>
                                        (file.name.toLowerCase().endsWith(
                                              '.wav',
                                            )
                                            ? 416
                                            : 901) +
                                        i,
                                  ))
                                    (
                                      value: id,
                                      label: id >= 901
                                          ? 'NAM · User Profile ${id - 900}'
                                          : 'IR · User IR ${id - 415}',
                                    ),
                                ],
                                onChanged: (id) => files.value = [
                                  for (var n = 0; n < files.value.length; n++)
                                    n == index
                                        ? BundleAsset(
                                            name: file.name,
                                            bytes: file.bytes,
                                            effectId: id == 0 ? null : id,
                                          )
                                        : files.value[n],
                                ],
                              ),
                            ],
                          ),
                        ),
                      if (files.value.isEmpty)
                        const Text(
                          'No original files attached yet.',
                          style: AppText.uiHint,
                        ),
                      if (archive.value != null)
                        Text(
                          'Captured snapshot · ${archive.value!.slots.length} slots. Reopening Backup reads a new snapshot.',
                          style: AppText.uiHint,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                message.value ??
                    ref.watch(presetLoadStatusProvider) ??
                    'No hardware contents are overwritten by backup.',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppText.uiHint,
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  SonicButton(
                    label: 'Close',
                    onPressed: busy.value ? null : () => Navigator.pop(context),
                  ),
                  SonicButton(
                    label: busy.value ? 'Reading…' : 'Export backup',
                    isAccent: true,
                    onPressed:
                        busy.value ||
                            !ref.watch(connectionStateProvider) ||
                            ref.watch(presetModifiedProvider)
                        ? null
                        : () => run(() async {
                            if (!identical(
                                  source,
                                  ref.read(deviceServiceProvider),
                                ) ||
                                source.connectionEpoch != epoch) {
                              throw StateError(
                                'Device connection changed. Reopen Backup before reading.',
                              );
                            }
                            archive.value ??= await captureUserSlots(
                              ref,
                              List.generate(50, (i) => i + 1),
                            );
                            final bundle = PresetBundle(
                              archive.value!,
                              files.value,
                            );
                            final doc = bundle.toJson();
                            PresetBundle.fromJson(
                              jsonDecode(jsonEncode(doc))
                                  as Map<String, dynamic>,
                            );
                            final saved = await saveBytesFile(
                              fileName:
                                  'PocketManager_User50_with_originals.json',
                              bytes: utf8.encode(jsonEncode(doc)),
                              extensions: ['json'],
                            );
                            message.value = saved == null
                                ? 'Backup cancelled'
                                : 'Saved 50 presets and ${files.value.length} original files. ${bundle.missingReferencedAssets.length} referenced audio slots still need originals; hardware audio was not read.';
                            ref.read(presetLoadStatusProvider.notifier).state =
                                message.value;
                          }),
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
