import 'dart:math' as math;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/command_library.dart';
import '../model/preset_ref.dart';
import '../state/device_providers.dart';
import '../state/names_providers.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'cfw_performance_controls.dart';
import 'preset_range_dialog.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';
import 'sonic_metrics.dart';

Future<PresetRef?> showPresetQuickPicker(BuildContext context) =>
    showGeneralDialog<PresetRef>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss preset picker',
      barrierColor: const Color(0x66000000),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            SonicMetrics.of(context).topBarHeight + 6,
            12,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: const Align(
            alignment: Alignment.topCenter,
            child: PresetQuickPicker(),
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -0.012),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          child: child,
        ),
      ),
    );

class PresetQuickPicker extends HookConsumerWidget {
  const PresetQuickPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inRange = ref.watch(useSetlistProvider);
    final range = ref.watch(activeSetlistProvider);
    final current = ref.watch(currentPresetProvider);
    final names = ref.watch(presetNamesProvider);
    final ready =
        ref.watch(connectionStateProvider) && !ref.watch(presetLoadingProvider);
    final bank = useState<PresetBank>(current?.bank ?? .user);
    final controller = useTextEditingController();
    final query = useValueListenable(controller).text;
    final slots = inRange
        ? [for (final number in range) PresetRef(.user, number)]
        : [for (var i = 1; i <= 50; i++) PresetRef(bank.value, i)];
    final choices = slots
        .where((p) => presetMatchesQuery(p, query, names))
        .toList();

    return SonicSurface(
      radius: 12,
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      child: SizedBox(
        width: 438,
        height: math.min(432, MediaQuery.sizeOf(context).height - 82),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    inRange ? 'Setlist presets' : 'Choose preset',
                    style: AppText.dialogTitle,
                  ),
                ),
                PresetRangeActions(
                  showToggle: SonicMetrics.of(context).isCompact,
                ),
                SonicIconButton(
                  icon: Icons.close,
                  label: 'Close preset picker',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CfwPerformanceControls(),
                        if (!inRange)
                          SonicSegmented<PresetBank>(
                            value: bank.value,
                            isExpanded: true,
                            segments: const [
                              (value: .user, label: 'User'),
                              (value: .factory, label: 'Factory'),
                            ],
                            onChanged: (value) => bank.value = value,
                          ),
                        const SizedBox(height: 8),
                        SonicField(
                          controller: controller,
                          hintText: 'Search by name or slot',
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  if (choices.isEmpty)
                    const SliverToBoxAdapter(
                      child: Center(
                        child: Text(
                          'No matching presets',
                          style: AppText.uiHint,
                        ),
                      ),
                    )
                  else
                    SliverList.separated(
                      itemCount: choices.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final preset = choices[index];
                        final label = presetChipLabel(preset, names);
                        return SonicButton(
                          label: label,
                          isAccent: current == preset,
                          onPressed: ready
                              ? () => Navigator.pop(context, preset)
                              : null,
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
