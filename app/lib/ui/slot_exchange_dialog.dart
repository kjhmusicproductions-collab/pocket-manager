import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart' show Scrollbar;

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../model/slot_move.dart';
import '../protocol/preset_name_codec.dart';
import '../state/data_providers.dart';
import '../state/device_providers.dart';
import '../state/names_providers.dart';
import '../state/preset_io.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';

Future<bool?> showSlotMoveDialog(
  BuildContext context, {
  required int source,
  required int boundary,
  List<int>? visibleSlots,
}) => showSonicDialog<bool>(
  context: context,
  builder: (_) => SlotMoveDialog(
    source: source,
    boundary: boundary,
    visibleSlots: visibleSlots,
  ),
);

class SlotMoveDialog extends HookConsumerWidget {
  const SlotMoveDialog({
    super.key,
    required this.source,
    required this.boundary,
    this.visibleSlots,
  });
  final int source;
  final int boundary;
  final List<int>? visibleSlots;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final message = useState<String?>(null);
    final names = ref.watch(presetNamesProvider);
    final dirty = ref.watch(presetModifiedProvider);
    final status = ref.watch(presetLoadStatusProvider);
    final mapping = visibleSlots == null
        ? planSlotMove(source, boundary)
        : planVisibleSlotMove(source, boundary, visibleSlots!);
    if (mapping.isEmpty) return const SizedBox();
    final destination = mapping.keys.first;
    Future<void> move() async {
      busy.value = true;
      final ok = await movePresetSlots(
        ref,
        source,
        boundary,
        visibleSlots: visibleSlots,
      );
      if (!context.mounted) return;
      busy.value = false;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        message.value = ref.read(presetLoadStatusProvider);
      }
    }

    final scroll = useScrollController();
    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 520,
        isScrollable: false,
        child: SizedBox(
          height: math.min(490, MediaQuery.sizeOf(context).height - 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Move User preset', style: AppText.uiTitle),
              const SizedBox(height: 12),
              Expanded(
                child: Scrollbar(
                  controller: scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: scroll,
                    padding: const EdgeInsets.only(right: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${PresetRef(.user, source).label} · ${names[PresetRef(.user, source)] ?? ''} → ${PresetRef(.user, destination).label}',
                          style: AppText.uiBody,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          visibleSlots == null
                              ? 'The other presets shift by one slot. ${mapping.length} device slots will change; names and settings move together.'
                              : 'Visible presets shift in order. ${mapping.length} device slots will change; hidden slots stay unchanged. Names and settings move together.',
                          style: AppText.uiBody,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'An automatic local recovery backup is saved before any slot is overwritten. Keep the pedal connected until every slot is verified. Use Preset Manager → Recovery if interrupted.',
                          style: AppText.uiHint,
                        ),
                        if (dirty)
                          const Text(
                            'Save your current edits before moving presets.',
                            style: AppText.uiBody,
                          ),
                        if (busy.value || message.value != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            busy.value
                                ? status ?? 'Reading slots…'
                                : message.value!,
                            style: AppText.uiBody,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  SonicButton(
                    label: 'Cancel',
                    onPressed: busy.value
                        ? null
                        : () => Navigator.pop(context, false),
                  ),
                  SonicButton(
                    label: busy.value ? 'Working…' : 'Move on hardware',
                    isAccent: true,
                    onPressed: !busy.value && !dirty ? move : null,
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

/// 交易使用對話框自己的 ref，避免排序或重新命名讓清單列卸載後失效。
Future<bool?> showRenameProgress(
  BuildContext context,
  PresetRef preset,
  String name,
) => showSonicDialog<bool>(
  context: context,
  builder: (_) => _RenameProgress(preset, name),
);

class _RenameProgress extends HookConsumerWidget {
  const _RenameProgress(this.preset, this.name);
  final PresetRef preset;
  final String name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final started = useRef(false);
    final done = useState(false);
    final status = ref.watch(presetLoadStatusProvider);
    useEffect(() {
      if (!started.value) {
        started.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          unawaited(() async {
            final ok = await renamePresetSlot(ref, preset, name);
            if (!context.mounted) return;
            if (ok) {
              Navigator.pop(context, true);
            } else {
              done.value = true;
            }
          }());
        });
      }
      return null;
    }, const []);
    return PopScope(
      canPop: done.value,
      child: SonicDialog(
        maxWidth: 420,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Text(
              done.value ? 'Rename not completed' : 'Renaming ${preset.label}…',
              style: AppText.dialogTitle,
            ),
            const SizedBox(height: 12),
            Text(
              status ?? 'Saving and verifying the new name…',
              style: AppText.dialogBody,
            ),
            if (done.value) ...[
              const SizedBox(height: 16),
              SonicButton(
                label: 'Close',
                onPressed: () => Navigator.pop(context, false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<bool?> showPresetRenameDialog(
  BuildContext context,
  PresetRef preset,
  String name,
) => showSonicDialog<bool>(
  context: context,
  builder: (_) => PresetRenameDialog(preset: preset, name: name),
);

class PresetRenameDialog extends HookConsumerWidget {
  const PresetRenameDialog({
    super.key,
    required this.preset,
    required this.name,
  });
  final PresetRef preset;
  final String name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController(text: name);
    final busy = useState(false);
    final error = useState<String?>(null);
    final dirty = ref.watch(presetModifiedProvider);
    final draftOnly = dirty || preset.bank == .factory;
    Future<void> rename() async {
      final data = ref.read(dataAssetsProvider).valueOrNull;
      final value = controller.text.trim();
      if (data == null ||
          value.isEmpty ||
          value.length > 10 ||
          normalizedPresetName(PresetNameCodec(data.characters), value) !=
              value) {
        error.value = 'Use 1–10 supported device characters';
        return;
      }
      if (!ref.read(connectionStateProvider) ||
          ref.read(currentPresetProvider) != preset ||
          ref.read(presetLoadingProvider)) {
        error.value =
            'Preset or connection changed. Close this dialog and resync.';
        return;
      }
      busy.value = true;
      try {
        if (draftOnly) {
          ref.read(presetDraftNameProvider.notifier).state = value;
          ref.read(presetModifiedProvider.notifier).state = true;
          ref.read(presetLoadStatusProvider.notifier).state =
              'Draft named "$value". Save chooses the hardware destination.';
          if (context.mounted) Navigator.pop(context, true);
        } else {
          final ok = await renamePresetSlot(ref, preset, value);
          if (!context.mounted) return;
          if (ok) {
            Navigator.pop(context, true);
          } else {
            error.value = ref.read(presetLoadStatusProvider);
          }
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Rename ${preset.label}', style: AppText.uiTitle),
            const SizedBox(height: 12),
            Text(
              draftOnly
                  ? 'Name the current edits. This does not overwrite a stored preset.'
                  : 'Back up this User slot, save its new name and verify it. The current sound is retained.',
              style: AppText.uiBody,
            ),
            const SizedBox(height: 12),
            IgnorePointer(
              ignoring: busy.value,
              child: SonicField(
                controller: controller,
                autofocus: true,
                maxLength: 10,
                onSubmitted: (_) {
                  if (!busy.value) rename();
                },
              ),
            ),
            if (error.value != null) ...[
              const SizedBox(height: 10),
              Text(error.value!, style: AppText.uiBody),
            ],
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                SonicButton(
                  label: 'Cancel',
                  onPressed: busy.value
                      ? null
                      : () => Navigator.pop(context, false),
                ),
                SonicButton(
                  label: busy.value
                      ? 'Verifying…'
                      : draftOnly
                      ? 'Name current edits'
                      : 'Save name to hardware',
                  isAccent: true,
                  onPressed: busy.value ? null : rename,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
