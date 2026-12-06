import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/device_model.dart';
import '../device/device_service.dart';
import '../device/firmware_profile.dart';
import '../device/transport.dart';
import '../device/transport_factory.dart';
import '../model/device_capabilities.dart';
import '../protocol/inbound_message.dart';

/// Which transport the app talks to the pedal over.
final transportKindProvider = StateProvider<TransportKind>((ref) => .usb);

/// The app's single [DeviceService], rebuilt when the transport changes. Native
/// libs are loaded once at startup (`initTransports`), so listening is sync.
final deviceServiceProvider = Provider<DeviceService>((ref) {
  final kind = ref.watch(transportKindProvider);
  final transport = createTransport(kind);

  final service = DeviceService(transport)..startListening();

  ref.onDispose(service.dispose);

  return service;
});

/// Available MIDI ports, one entry per direction (dev tooling).
final midiPortsProvider = FutureProvider<List<({String name, bool isInput})>>((
  ref,
) async {
  final devices = await enumerateMidiDevices();

  return [
    for (final d in devices) ...[
      if (d.hasInput) (name: d.name, isInput: true),
      if (d.hasOutput) (name: d.name, isInput: false),
    ],
  ];
});

/// Classified inbound messages from the device.
final inboundProvider = StreamProvider<InboundMessage>(
  (ref) => ref.watch(deviceServiceProvider).inbound,
);

/// Whether a device connection is currently open (set by the UI on connect).
final connectionStateProvider = StateProvider<bool>((ref) => false);

/// User-confirmed firmware; MIDI and BLE names cannot identify CFW.
final firmwareProfileProvider = StateProvider<FirmwareProfile>(
  (ref) => FirmwareProfile.unconfirmed,
);

/// A CFW version observed in this connection's device reply. Null means the
/// protocol did not expose an explicit marker; it never implies stock.
final detectedCfwVersionProvider = StateProvider<String?>((ref) => null);

/// A user's saved version confirmation, separate from device readback.
final confirmedCfwVersionProvider = StateProvider<String?>((ref) => null);

/// The connected CFW profile with an explicitly detected or confirmed version.
final cfw115SessionProvider = Provider<bool>((ref) {
  final detected = ref.watch(detectedCfwVersionProvider);
  final confirmed = ref.watch(confirmedCfwVersionProvider);
  return ref.watch(connectionStateProvider) &&
      ref.watch(effectiveDeviceModelProvider) == DeviceModel.pocketMaster &&
      ref.watch(firmwareProfileProvider) == FirmwareProfile.pocketMasterCfw &&
      (detected ?? confirmed) == '1.1.5';
});

/// The last BLE device name connected to (for auto-reconnect on a drop).
final lastBleTargetProvider = StateProvider<String?>((ref) => null);

/// The real name of the currently connected device — the BLE advertised name or
/// the USB MIDI port name — shown in the status. Null when disconnected.
final connectedDeviceNameProvider = StateProvider<String?>((ref) => null);

/// The device model detected from the connection (name-based today). Set on
/// connect, reset to [DeviceModel.unknown] on disconnect. A future SysEx
/// identity / VID:PID path would set this directly.
final detectedDeviceModelProvider = StateProvider<DeviceModel>(
  (ref) => .unknown,
);

/// A manual model override from the settings selector; wins over detection when
/// non-null (null = Auto). The escape hatch for a device whose enumeration name
/// we don't recognize.
final deviceModelOverrideProvider = StateProvider<DeviceModel?>((ref) => null);

/// The model the UI gates the effect/amp pickers on: the manual override if set,
/// otherwise the detected model.
final effectiveDeviceModelProvider = Provider<DeviceModel>((ref) {
  final manual = ref.watch(deviceModelOverrideProvider);
  if (manual != null) return manual;
  // Shared Smart Box names cannot prove a model. Keep the known editor
  // connection usable, but expose only the conservative Pocket Master set.
  if (isSharedEditorName(ref.watch(connectedDeviceNameProvider))) {
    return DeviceModel.pocketMaster;
  }
  return ref.watch(detectedDeviceModelProvider);
});

/// True while an auto-reconnect retry loop is in flight (disables Connect,
/// prevents a second overlapping loop).
final reconnectingProvider = StateProvider<bool>((ref) => false);

/// Transport connection-state events (BLE true/false); empty for USB.
final connectionEventsProvider = StreamProvider<bool>(
  (ref) =>
      ref.watch(deviceServiceProvider).connectionEvents ??
      const Stream<bool>.empty(),
);
