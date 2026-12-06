import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../state/cfw_performance.dart';
import '../state/device_providers.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

class CfwPerformanceControls extends HookConsumerWidget {
  const CfwPerformanceControls({super.key, this.settings = false});
  final bool settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeChannel = ref.watch(cfwPerformanceChannelProvider);
    final channel = useState(activeChannel ?? 1);
    if (!ref.watch(supportsCfwPerformanceProvider)) {
      return const SizedBox.shrink();
    }
    final connected = ref.watch(connectionStateProvider);
    final ready = activeChannel != null && !ref.watch(presetLoadingProvider);
    if (!settings && activeChannel == null) {
      if (!connected) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SonicButton(
          label: 'Set up Stomp & Scenes',
          onPressed: ref.watch(presetLoadingProvider)
              ? null
              : () => showSonicDialog<void>(
                  context: context,
                  builder: (context) => SonicDialog(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CfwPerformanceControls(settings: true),
                        Align(
                          alignment: Alignment.centerRight,
                          child: SonicButton(
                            label: 'Done',
                            onPressed: () => Navigator.pop(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      );
    }

    const modes = [
      CfwPerformanceCommand.presetMode,
      CfwPerformanceCommand.stompMode,
      CfwPerformanceCommand.sceneMode,
    ];
    const switches = [CfwPerformanceCommand.fs1, CfwPerformanceCommand.fs2];
    const scenes = [
      CfwPerformanceCommand.base,
      CfwPerformanceCommand.scene1,
      CfwPerformanceCommand.scene2,
    ];
    Widget buttons(List<CfwPerformanceCommand> commands) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final command in commands)
          SonicButton(
            minWidth: 52,
            height: 36,
            label: command.label,
            onPressed: ready ? () => sendCfwPerformance(ref, command) : null,
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            settings ? 'CFW footswitch mode' : 'CFW performance',
            style: AppText.uiLabel,
          ),
          const SizedBox(height: 6),
          if (settings) ...[
            const Text(
              'Set the pedal to the CFW Stock MIDI map. Match its channel (All → 1).',
              style: AppText.uiHint,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SonicDropdown<int>(
                  value: activeChannel ?? channel.value,
                  isEnabled: connected && activeChannel == null,
                  items: [
                    for (var n = 1; n <= 16; n++)
                      (value: n, label: 'MIDI CH $n'),
                  ],
                  onChanged: (value) => channel.value = value,
                ),
                SonicButton(
                  label: activeChannel == null
                      ? 'Enable CFW Stock MIDI'
                      : 'Disconnect MIDI controls',
                  onPressed: !connected || ref.watch(presetLoadingProvider)
                      ? null
                      : () {
                          final device = ref.read(deviceServiceProvider);
                          ref
                              .read(cfwMidiSetupProvider.notifier)
                              .state = activeChannel == null
                              ? (
                                  device: device,
                                  epoch: device.connectionEpoch,
                                  channel: channel.value,
                                )
                              : null;
                        },
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          buttons(modes),
          if (!settings) ...[
            const SizedBox(height: 6),
            buttons(switches),
            const SizedBox(height: 6),
            buttons(scenes),
          ],
          const SizedBox(height: 8),
          Text(
            settings
                ? 'Scene mode needs scenes in the preset. Check the active mode on the pedal.'
                : 'Press a scene again for Base. FS1 and FS2 toggle saved Stomp groups.',
            style: AppText.uiHint,
          ),
        ],
      ),
    );
  }
}
