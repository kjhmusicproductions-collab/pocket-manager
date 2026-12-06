import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../audio/measurement_capture.dart';
import '../device/device_service.dart';
import '../device/firmware_profile.dart';
import '../model/preset_ref.dart';
import '../model/smart_gain.dart';
import '../protocol/inbound_message.dart';
import 'data_providers.dart';
import 'device_providers.dart';
import 'hardware_sync.dart';
import 'preset_providers.dart';
import 'smart_gain_providers.dart' show measurementContext;

typedef GainTake = ({
  PresetRef preset,
  int epoch,
  Object service,
  String setup,
  String tone,
  int volume,
  LoudnessMeasurement audio,
});

final smartGainTargetTakeProvider = StateProvider<GainTake?>((_) => null);

typedef GainCalibration = ({GainTake first, GainTake second, double slope});

final smartGainCalibrationProvider = StateProvider<GainCalibration?>(
  (_) => null,
);

bool sameGainSetup(GainTake a, GainTake b) =>
    a.epoch == b.epoch && identical(a.service, b.service) && a.setup == b.setup;

bool calibrationCovers(GainCalibration calibration, GainTake current) {
  if (!sameGainSetup(calibration.first, current)) return false;
  final a = calibration.first.volume;
  final b = calibration.second.volume;
  final span = (b - a).abs();
  return current.volume >= (a < b ? a : b) - span &&
      current.volume <= (a > b ? a : b) + span;
}

/// Read the explicitly reported volume field. The general preset UI decoder
/// uses a display default if it is missing, which cannot verify a write.
({int volume, String tone}) parseGainReadback(String dump) {
  final hex = dump.toUpperCase();
  if (hex.length < 422 || hex.substring(22, 30) != '01020401') {
    throw StateError('Incomplete preset readback');
  }
  const marker = '01020000040000';
  final firstPacket = hex.substring(30, 422);
  final index = firstPacket.indexOf(marker);
  final start = 30 + index + marker.length;
  if (index < 0 ||
      index.isOdd ||
      start + 8 > 422 ||
      firstPacket.indexOf(marker, index + marker.length) != -1) {
    throw StateError('Preset Volume was not reported unambiguously');
  }
  final digits = hex.substring(start, start + 8);
  final value = int.tryParse(
    '${digits[5]}${digits[7]}${digits[1]}${digits[3]}',
    radix: 16,
  );
  if (value == null ||
      value > 100 ||
      !RegExp(r'^(0[0-9A-F]){4}$').hasMatch(digits)) {
    throw StateError('Preset Volume was not reported correctly');
  }
  // Ignore the transport header and the one field being calibrated.
  return (
    volume: value,
    tone: hex.substring(30, start) + hex.substring(start + 8),
  );
}

Future<GainTake> measureGainTake(
  WidgetRef ref,
  MeasurementCapture capture,
  InputDevice input,
  void Function(String) progress,
) => _withLiveGainSlot(ref, input, (preset, service, epoch, setup, read) async {
  final before = await read();
  final audio = await capture.capture(
    input,
    seconds: 8,
    onTick: (remaining) => progress('Play the same phrase · $remaining s'),
  );
  final after = await read();
  if (before != after) {
    throw StateError(
      'Preset or volume changed during the take. Measure again.',
    );
  }
  if (audio.lufs == null || audio.lufs! < -60 || audio.samplePeakDbfs > -0.3) {
    throw StateError(
      'The take is too quiet or clipping. Check the processed USB input.',
    );
  }
  return (
    preset: preset,
    epoch: epoch,
    service: service,
    setup: setup,
    tone: after.tone,
    volume: after.volume,
    audio: audio,
  );
});

bool sameGainTone(GainTake a, GainTake b) =>
    a.preset == b.preset && sameGainSetup(a, b) && a.tone == b.tone;

Future<void> applyGainVolume(
  WidgetRef ref,
  InputDevice input,
  GainTake take,
  int volume,
) => _withLiveGainSlot(ref, input, (preset, service, epoch, setup, read) async {
  if (ref.read(firmwareProfileProvider) == FirmwareProfile.unconfirmed) {
    throw StateError(
      'Confirm the pedal firmware in Settings before applying a volume.',
    );
  }
  if (preset != take.preset ||
      epoch != take.epoch ||
      !identical(service, take.service) ||
      setup != take.setup) {
    throw StateError('Preset or connection changed. Measure again.');
  }
  final live = await read();
  if (live.volume != take.volume || live.tone != take.tone) {
    throw StateError('The preset changed after measurement. Measure again.');
  }
  final frame = ref
      .read(dataAssetsProvider)
      .valueOrNull
      ?.commands
      .globalCommand('presetVolume', volume);
  if (frame == null) throw StateError('Preset Volume control is unavailable.');
  // The command changes one field in the live buffer. Confirm on the pedal
  // before reporting success, since transports can accept a frame the pedal
  // does not apply.
  await service.sendFrame(frame);
  if (ref.context.mounted &&
      service.connectionEpoch == epoch &&
      identical(ref.read(deviceServiceProvider), service) &&
      ref.read(currentPresetProvider) == preset) {
    ref.read(presetModifiedProvider.notifier).state = true;
  }
  final actual = await read();
  if (actual.volume != volume || actual.tone != take.tone) {
    throw StateError(
      'Could not verify the applied volume. Check the pedal before saving.',
    );
  }
  final state = ref.read(currentPresetStateProvider);
  if (state != null) {
    ref.read(currentPresetStateProvider.notifier).state = state.copyWith(
      presetVolume: volume,
    );
  }
  ref.read(presetLoadStatusProvider.notifier).state =
      '${preset.label} · Preset Volume $volume · unsaved';
});

Future<T> _withLiveGainSlot<T>(
  WidgetRef ref,
  InputDevice input,
  Future<T> Function(
    PresetRef preset,
    DeviceService service,
    int epoch,
    String setup,
    Future<({int volume, String tone})> Function() read,
  )
  operation,
) async {
  final preset = ref.read(currentPresetProvider);
  if (preset == null ||
      !ref.read(connectionStateProvider) ||
      ref.read(presetLoadingProvider)) {
    throw StateError('Connect the pedal and select a preset.');
  }
  final service = ref.read(deviceServiceProvider);
  final epoch = service.connectionEpoch;
  final setup = measurementContext(ref, input);
  void checkSession() {
    if (!ref.context.mounted ||
        !ref.read(connectionStateProvider) ||
        !identical(ref.read(deviceServiceProvider), service) ||
        service.connectionEpoch != epoch ||
        ref.read(currentPresetProvider) != preset ||
        measurementContext(ref, input) != setup) {
      throw StateError('Connection or audio setup changed. Measure again.');
    }
  }

  Future<void> checkSlot() async {
    checkSession();
    final response = await service.requestPresetIndex();
    checkSession();
    final event = response == null
        ? null
        : classifyHardwareSync(DataFrame(response));
    if (event is! PresetSelected || event.preset != preset) {
      throw StateError(
        'Could not verify the current preset slot. Check the pedal and reconnect if needed.',
      );
    }
  }

  Future<({int volume, String tone})> read() async {
    await checkSlot();
    final dump = await service.requestStateDump(
      timeout: const Duration(seconds: 3),
    );
    await checkSlot();
    if (dump == null) throw StateError('The pedal did not return the preset.');
    return parseGainReadback(dump);
  }

  final loading = ref.read(presetLoadingProvider.notifier);
  loading.state = true;
  try {
    await service.flushWrites();
    return await operation(preset, service, epoch, setup, read);
  } finally {
    loading.state = false;
  }
}
