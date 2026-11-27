import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_ref.dart';
import '../model/slot_move.dart';
import '../state/names_providers.dart';
import '../state/preset_io.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

Future<bool?> showSlotMoveDialog(
  BuildContext context, {
  required int source,
  required int boundary,
}) => showSonicDialog<bool>(
  context: context,
  builder: (_) => SlotMoveDialog(source: source, boundary: boundary),
);

class SlotMoveDialog extends HookConsumerWidget {
  const SlotMoveDialog({
    super.key,
    required this.source,
    required this.boundary,
  });
  final int source;
  final int boundary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final message = useState<String?>(null);
    final names = ref.watch(presetNamesProvider);
    final dirty = ref.watch(presetModifiedProvider);
    final status = ref.watch(presetLoadStatusProvider);
    final mapping = planSlotMove(source, boundary);
    if (mapping.isEmpty) return const SizedBox();
    final destination = mapping.keys.first;
    Future<void> move() async {
      busy.value = true;
      final ok = await movePresetSlots(ref, source, boundary);
      if (!context.mounted) return;
      busy.value = false;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        message.value = ref.read(presetLoadStatusProvider);
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 480,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            const Text('Move User preset', style: AppText.dialogTitle),
            const SizedBox(height: 12),
            Text(
              '${PresetRef(.user, source).label} · ${names[PresetRef(.user, source)] ?? ''} → ${PresetRef(.user, destination).label}',
              style: AppText.dialogBody,
            ),
            const SizedBox(height: 10),
            Text(
              'The other presets shift by one slot. ${mapping.length} device slots will change; names and settings move together.',
              style: AppText.dialogBody,
            ),
            const SizedBox(height: 10),
            const Text(
              'An automatic local recovery backup is saved before any slot is overwritten. Keep the pedal connected until every slot is verified. Use Preset Manager → Recovery if interrupted.',
              style: AppText.inputHint,
            ),
            if (dirty)
              const Text(
                'Save your current edits before moving presets.',
                style: AppText.dialogBody,
              ),
            if (busy.value || message.value != null) ...[
              const SizedBox(height: 10),
              Text(
                busy.value ? status ?? 'Reading slots…' : message.value!,
                style: AppText.dialogBody,
              ),
            ],
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: .end,
              children: [
                SonicButton(
                  label: 'Cancel',
                  onPressed: busy.value
                      ? null
                      : () => Navigator.pop(context, false),
                ),
                const SizedBox(width: 10),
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
