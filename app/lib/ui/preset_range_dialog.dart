import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/preset_setlist.dart';
import '../state/device_providers.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../state/preset_storage.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';

Future<void> showPresetRangeDialog(BuildContext context) =>
    showSonicDialog<void>(
      context: context,
      builder: (_) => const PresetRangeDialog(),
    );

class PresetRangeActions extends ConsumerWidget {
  const PresetRangeActions({
    super.key,
    this.showToggle = true,
    this.compact = true,
  });
  final bool showToggle;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(useSetlistProvider);
    final busy = ref.watch(presetLoadingProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showToggle)
          SonicIconButton(
            icon: active ? Icons.repeat_on_outlined : Icons.repeat,
            label: active
                ? 'Setlist Range on · turn off'
                : 'Setlist Range off · turn on',
            color: active ? Palette.accent : null,
            size: 17,
            targetSize: compact ? 44 : 32,
            padding: const EdgeInsets.all(5),
            onPressed: busy ? null : () => setSetlistEnabled(ref, !active),
          ),
        SonicIconButton(
          icon: Icons.playlist_play_outlined,
          label: 'Edit or reset Setlist Range',
          size: 17,
          targetSize: compact ? 44 : 32,
          padding: const EdgeInsets.all(5),
          onPressed: busy ? null : () => showPresetRangeDialog(context),
        ),
      ],
    );
  }
}

class PresetRangeDialog extends HookConsumerWidget {
  const PresetRangeDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = ref.read(activeSetlistProvider);
    final contiguous =
        List.generate(slots.length, (i) => slots.first + i).join(',') ==
        slots.join(',');
    final text = useTextEditingController(
      text: contiguous && slots.length > 1
          ? '${slots.first}-${slots.last}'
          : slots.join(','),
    );
    final loop = useState(ref.read(useSetlistProvider));
    final canLoop = supportsConnectedLiveControl(
      ref.watch(firmwareProfileProvider),
    );
    final hide = useState(ref.read(hideUnusedPresetsProvider));
    final error = useState<String?>(null);
    final busy = useState(false);
    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 440,
        isScrollable: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Setlist Range', style: AppText.uiTitle),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'User slots · range or performance order',
                      style: AppText.uiLabel,
                    ),
                    const SizedBox(height: 8),
                    SonicField(controller: text, hintText: '1-10 or 1,3,7'),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Loop navigation', style: AppText.uiBody),
                        ),
                        SonicToggle(
                          value: loop.value,
                          onChanged: busy.value || !canLoop
                              ? null
                              : (v) => loop.value = v,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Hide unused slots',
                            style: AppText.uiBody,
                          ),
                        ),
                        SonicToggle(
                          value: hide.value,
                          onChanged: busy.value ? null : (v) => hide.value = v,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Looping redirects Stock 1.3.3 or CFW 1.1.x while this app stays connected. Another slot may sound briefly. Hide only filters the browser; hardware slots remain unchanged. CFW native order is separate from this range.',
                      style: AppText.uiHint,
                    ),
                    if (error.value != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error.value!,
                          style: AppText.uiHint.copyWith(color: Palette.error),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                SonicIconButton(
                  icon: Icons.restart_alt,
                  label: 'Reset to P01–P10 with loop and hide off',
                  onPressed: busy.value
                      ? null
                      : () {
                          text.text = '1-10';
                          loop.value = false;
                          hide.value = false;
                        },
                ),
                SonicButton(
                  label: 'Cancel',
                  onPressed: busy.value ? null : () => Navigator.pop(context),
                ),
                SonicButton(
                  label: busy.value ? 'Applying…' : 'Apply',
                  isAccent: true,
                  onPressed: busy.value || ref.watch(presetLoadingProvider)
                      ? null
                      : () async {
                          busy.value = true;
                          try {
                            final parsed = parsePresetSetlist(text.text);
                            await (await ref.read(
                              presetStorageProvider.future,
                            )).update((s) {
                              s['setlist'] = parsed;
                              s['useSetlist'] = loop.value;
                              s['hideUnused'] = hide.value;
                            });
                            if (!context.mounted) return;
                            ref.read(activeSetlistProvider.notifier).state =
                                parsed;
                            ref.read(useSetlistProvider.notifier).state =
                                loop.value;
                            ref.read(hideUnusedPresetsProvider.notifier).state =
                                hide.value;
                            ref.read(presetLoadStatusProvider.notifier).state =
                                'Preset range updated · loop ${loop.value ? 'on' : 'off'}';
                            Navigator.pop(context);
                          } catch (e) {
                            if (context.mounted) error.value = '$e';
                          } finally {
                            if (context.mounted) busy.value = false;
                          }
                        },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
