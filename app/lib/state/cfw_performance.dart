import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/device_model.dart';
import '../device/device_service.dart';
import '../device/firmware_profile.dart';
import 'device_providers.dart';
import 'preset_providers.dart';

// CFW's Stock MIDI map. The numbers are not safe to use with a Custom map.
enum CfwPerformanceCommand {
  presetMode('Preset', 112, 0),
  stompMode('Stomp', 112, 127),
  sceneMode('Scene', 113, 127),
  base('Base', 85, 127),
  scene1('Scene 1', 82, 127),
  scene2('Scene 2', 83, 127),
  fs1('FS1', 80, 127),
  fs2('FS2', 81, 127);

  const CfwPerformanceCommand(this.label, this.control, this.value);
  final String label;
  final int control;
  final int value;
}

typedef CfwMidiSetup = ({DeviceService device, int epoch, int channel});
final cfwMidiSetupProvider = StateProvider<CfwMidiSetup?>((_) => null);

final supportsCfwPerformanceProvider = Provider<bool>((ref) {
  return ref.watch(firmwareProfileProvider) ==
          FirmwareProfile.pocketMasterCfw &&
      ref.watch(effectiveDeviceModelProvider) == DeviceModel.pocketMaster;
});

final cfwPerformanceChannelProvider = Provider<int?>((ref) {
  final setup = ref.watch(cfwMidiSetupProvider);
  final device = ref.watch(deviceServiceProvider);
  if (setup == null ||
      !ref.watch(supportsCfwPerformanceProvider) ||
      !ref.watch(connectionStateProvider) ||
      !identical(setup.device, device) ||
      setup.epoch != device.connectionEpoch) {
    return null;
  }
  return setup.channel;
});

Future<void> sendCfwPerformance(
  WidgetRef ref,
  CfwPerformanceCommand command,
) async {
  final channel = ref.read(cfwPerformanceChannelProvider);
  if (channel == null || ref.read(presetLoadingProvider)) return;
  final device = ref.read(deviceServiceProvider);
  final epoch = device.connectionEpoch;
  final loading = ref.read(presetLoadingProvider.notifier);
  loading.state = true;
  try {
    await device.sendControlChange(channel, command.control, command.value);
    if (!ref.context.mounted || device.connectionEpoch != epoch) return;
    await refreshDecodedState(ref);
    if (!ref.context.mounted || device.connectionEpoch != epoch) return;
    ref.read(presetLoadStatusProvider.notifier).state =
        'Sent ${command.label} · check the pedal for its active mode or scene';
  } catch (error) {
    if (ref.context.mounted && device.connectionEpoch == epoch) {
      ref.read(presetLoadStatusProvider.notifier).state =
          'Could not send ${command.label} · $error';
    }
  } finally {
    loading.state = false;
  }
}
