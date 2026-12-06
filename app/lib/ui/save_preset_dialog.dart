import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_naming.dart';
import '../model/preset_ref.dart';
import '../protocol/preset_name_codec.dart';
import '../state/data_providers.dart';
import '../state/device_providers.dart';
import '../state/names_providers.dart';
import '../state/preset_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';
import 'sonic_metrics.dart';

Future<bool?> showSavePresetDialog(BuildContext context) =>
    showSonicDialog<bool>(
      context: context,
      builder: (_) => const SavePresetDialog(),
    );

/// Name + physical target slot. Failures remain visible in the dialog.
class SavePresetDialog extends HookConsumerWidget {
  const SavePresetDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = useMemoized(() => ref.read(currentPresetProvider));
    final names = ref.watch(presetNamesProvider);
    final cfw = ref.watch(cfw115SessionProvider);
    final data = ref.watch(dataAssetsProvider).valueOrNull;
    final initial = useMemoized(() {
      final selected = ref.read(currentSelectedEffectsProvider);
      final amp = data?.effects.byId(selected[3] ?? selected[9] ?? -1)?.name;
      return suggestPresetName(
        draft: ref.read(presetDraftNameProvider),
        stored: names[current],
        amp: amp,
      );
    });
    final name = useTextEditingController(text: initial);
    final nameText = useValueListenable(name).text;
    final slot = useState(current?.bank == .user ? current!.number : 1);
    final saving = useState(false);
    final error = useState<String?>(null);
    final compact = SonicMetrics.of(context).isCompact;
    final normalized = data == null
        ? nameText.trim()
        : normalizedPresetName(PresetNameCodec(data.characters), nameText);
    final valid =
        nameText.trim().isNotEmpty &&
        nameText.trim().length <= 10 &&
        normalized == nameText.trim();
    final target = PresetRef(.user, slot.value);

    Future<void> save() async {
      if (!valid || saving.value) return;
      saving.value = true;
      error.value = null;
      final ok = await savePreset(ref, slot.value, name.text);
      if (!context.mounted) return;
      saving.value = false;
      if (ok) {
        Navigator.pop(context, true);
      } else {
        error.value =
            ref.read(presetLoadStatusProvider) ??
            'Unable to save. Connect a supported device and load a preset.';
      }
    }

    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Save preset', style: AppText.dialogTitle),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: .spaceBetween,
          children: [
            const Text('Preset name', style: AppText.inputLabel),
            Text('${nameText.length}/10', style: AppText.inputHint),
          ],
        ),
        const SizedBox(height: 6),
        IgnorePointer(
          ignoring: saving.value,
          child: SonicField(
            controller: name,
            autofocus: true,
            maxLength: 10,
            hintText: 'Name',
            style: AppText.input,
            onSubmitted: (_) {
              if (compact && MediaQuery.viewInsetsOf(context).bottom > 0) {
                return;
              }
              save();
            },
          ),
        ),
        if (!valid && nameText.isNotEmpty)
          Text(
            'Use up to 10 device-supported characters (A–Z, numbers and punctuation).',
            style: AppText.inputHint.copyWith(color: Palette.error),
          ),
        const SizedBox(height: 12),
        if (!cfw) ...[
          const Text('Device User slot', style: AppText.inputLabel),
          const SizedBox(height: 6),
          SonicDropdown<int>(
            value: slot.value,
            width: 260,
            items: [
              for (var n = 1; n <= 50; n++)
                (value: n, label: PresetRef(.user, n).label),
            ],
            isEnabled: !saving.value,
            onChanged: (v) => slot.value = v,
          ),
          const SizedBox(height: 8),
          Text(
            'Will replace ${target.label}: ${names[target] ?? 'name not loaded'}. Factory slots remain read-only.',
            style: AppText.dialogBody,
          ),
          const SizedBox(height: 6),
          const Text(
            'The suggested name is saved to the pedal and used for JSON export. Saving includes a reload and verification.',
            style: AppText.inputHint,
          ),
        ] else ...[
          Text('Save to ${target.label}', style: AppText.inputLabel),
          const SizedBox(height: 6),
          const Text(
            'Stores the live edit in Base, keeps the existing Scenes and verifies both after reloading.',
            style: AppText.inputHint,
          ),
        ],
        if (error.value != null) ...[
          const SizedBox(height: 10),
          Text(
            error.value!,
            style: AppText.dialogBody.copyWith(color: Palette.error),
          ),
        ],
      ],
    );
    return PopScope(
      canPop: !saving.value,
      child: SonicDialog(
        maxWidth: 440,
        isScrollable: !cfw,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cfw)
              Flexible(child: SingleChildScrollView(child: fields))
            else
              fields,
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: .end,
              children: [
                SonicButton(
                  label: 'Cancel',
                  onPressed: saving.value
                      ? null
                      : () => Navigator.pop(context, false),
                ),
                const SizedBox(width: 10),
                SonicButton(
                  label: saving.value ? 'Verifying…' : 'Save',
                  isAccent: true,
                  onPressed: valid && !saving.value ? save : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
