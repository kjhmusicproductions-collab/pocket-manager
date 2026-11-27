import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../audio/measurement_capture.dart';
import '../device/preset_session.dart';
import '../model/smart_gain.dart';
import '../protocol/param_value_key.dart';
import 'data_providers.dart';
import 'device_providers.dart';
import 'preset_providers.dart';

class ReferenceTake {
  const ReferenceTake(this.measurement, this.presetJson, this.contextKey);
  final LoudnessMeasurement measurement;
  final String presetJson;
  // 換輸入、主音量或設備後不能把舊讀數當成同一個量測環境。
  final String contextKey;
}

final smartGainReferencesProvider = StateProvider<Map<int, ReferenceTake>>(
  (_) => const {},
);

String measurementContext(WidgetRef ref, InputDevice input) =>
    '${ref.read(effectiveDeviceModelProvider).name}|${ref.read(connectedDeviceNameProvider)}|${input.id}|${ref.read(globalVolumeProvider)}';

Future<void> measureReference(
  WidgetRef ref,
  MeasurementCapture capture,
  InputDevice input,
  void Function(String) progress,
) async {
  final current = ref.read(currentPresetProvider);
  if (ref.read(presetLoadingProvider) ||
      ref.read(presetModifiedProvider) ||
      !ref.read(connectionStateProvider) ||
      current?.bank != .user ||
      current!.number > 10) {
    throw StateError('Load a saved P01–P10 preset first');
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  if (data == null) throw StateError('Device data is not ready');
  ref.read(presetLoadingProvider.notifier).state = true;
  try {
    final session = PresetSession(
      ref.read(deviceServiceProvider),
      data,
      ref.read(effectiveDeviceModelProvider),
    );
    final snapshot = await session.capture(current.label);
    final key = measurementContext(ref, input);
    final result = await capture.capture(
      input,
      seconds: 10,
      onTick: (s) => progress('Play the same reference phrase · $s s'),
    );
    if (result.lufs == null ||
        result.lufs! < -60 ||
        result.samplePeakDbfs > -0.3) {
      throw StateError(
        'Reference is silent, too quiet or clipping. Check USB audio routing.',
      );
    }
    if (key != measurementContext(ref, input)) {
      throw StateError('Measurement setup changed');
    }
    ref.read(smartGainReferencesProvider.notifier).state = {
      ...ref.read(smartGainReferencesProvider),
      current.number: ReferenceTake(result, jsonEncode(snapshot.document), key),
    };
  } finally {
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// 所有校正只改 live preset，使用者試聽後再按原本的 Save 寫入 flash。
Future<String> autoLevelCurrent(
  WidgetRef ref,
  MeasurementCapture capture,
  InputDevice input,
  void Function(String) progress,
) async {
  final current = ref.read(currentPresetProvider);
  if (ref.read(presetLoadingProvider) ||
      !ref.read(connectionStateProvider) ||
      current == null) {
    throw StateError('Connect and load a preset first');
  }
  if (current.bank == .user && current.number <= 10) {
    throw StateError('P01–P10 are reference presets and are protected');
  }
  final refs = ref.read(smartGainReferencesProvider);
  final key = measurementContext(ref, input);
  if (refs.values.any((r) => r.contextKey != key)) {
    throw StateError(
      'Input, device or master level changed. Re-measure references.',
    );
  }
  final target = referenceMedian({
    for (final e in refs.entries) e.key: e.value.measurement,
  });
  final data = ref.read(dataAssetsProvider).valueOrNull;
  final initial = ref.read(currentPresetStateProvider);
  if (data == null || initial == null) {
    throw StateError('Load a complete preset first');
  }
  final service = ref.read(deviceServiceProvider);
  final dirty = ref.read(presetModifiedProvider);
  final initialVolume = initial.presetVolume;
  var volume = initialVolume;
  var accepted = false;
  ref.read(presetLoadingProvider.notifier).state = true;
  Future<void> setVolume(int value) async {
    final frame = data.commands.globalCommand('presetVolume', value);
    if (frame == null) throw StateError('Unsupported preset volume');
    await service.sendFrame(frame);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    volume = value;
  }

  try {
    double? slope;
    double? previousLufs;
    int? previousVolume;
    double? firstLufs;
    LoudnessMeasurement? measured;
    for (var iteration = 0; iteration < 10; iteration++) {
      measured = await capture.capture(
        input,
        seconds: 8,
        onTick: (s) => progress(
          'Repeat the same phrase · pass ${iteration + 1}/10 · $s s',
        ),
      );
      final loudness = measured.lufs;
      if (loudness == null || loudness < -60) {
        throw StateError('No usable guitar signal; check USB input');
      }
      firstLufs ??= loudness;
      if (key != measurementContext(ref, input)) {
        throw StateError('Measurement setup changed');
      }
      if (measured.samplePeakDbfs > -0.3 || loudness - firstLufs > 6.5) {
        throw StateError('Peak/gain limit reached; original level restored');
      }
      if (previousLufs != null &&
          previousVolume != null &&
          volume != previousVolume) {
        final response = (loudness - previousLufs) / (volume - previousVolume);
        if (response <= 0.03) {
          throw StateError(
            'Inconsistent performance or output response. Use a repeated DI phrase and retry.',
          );
        }
        slope = response;
      }
      final boundedTarget = target.clamp(firstLufs - 6, firstLufs + 6);
      final next = nextMeasuredVolume(
        currentVolume: volume,
        currentLufs: loudness,
        targetLufs: boundedTarget,
        samplePeakDbfs: measured.samplePeakDbfs,
        measuredDbPerUnit: slope,
      );
      if (next == volume || iteration == 9) break;
      previousLufs = loudness;
      previousVolume = volume;
      await setVolume(next);
    }
    accepted = true;
    ref.read(presetModifiedProvider.notifier).state =
        dirty || volume != initialVolume;
    final error = (measured!.lufs! - target).abs();
    return '${error <= 0.7 ? 'Matched reference' : 'Best measured result; target not yet reached'}: ${measured.lufs!.toStringAsFixed(1)} LUFS (target ${target.toStringAsFixed(1)}). Preset volume $initialVolume → $volume. Audition, then Save.';
  } finally {
    if (!accepted) {
      await setVolume(initialVolume);
      ref.read(presetModifiedProvider.notifier).state = dirty;
    }
    await refreshDecodedState(ref);
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}

/// 輸出端底噪不能換算為 Gate 的 0–100 刻度；直接量測各刻度的抑制量。
/// 最小可抑制 12 dB 的刻度只是候選值，必須另聽延音與弱奏。
Future<String> autoGateCurrent(
  WidgetRef ref,
  MeasurementCapture capture,
  InputDevice input,
  void Function(String) progress,
) async {
  final current = ref.read(currentPresetProvider);
  if (ref.read(presetLoadingProvider) ||
      !ref.read(connectionStateProvider) ||
      current == null) {
    throw StateError('Connect and load a preset first');
  }
  if (current.bank == .user && current.number <= 10) {
    throw StateError('P01–P10 are protected reference presets');
  }
  final data = ref.read(dataAssetsProvider).valueOrNull;
  final original = ref.read(currentPresetStateProvider);
  final threshold = ref.read(currentParametersProvider)[0]?[0];
  if (data == null || original == null || threshold == null) {
    throw StateError('Gate state is unavailable');
  }
  final service = ref.read(deviceServiceProvider);
  final dirty = ref.read(presetModifiedProvider);
  var accepted = false;
  ref.read(presetLoadingProvider.notifier).state = true;
  Future<void> send(String? frame) async {
    if (frame == null) throw StateError('Gate command unavailable');
    await service.sendFrame(frame);
    // Delay/reverb tails must decay before treating the input as a noise floor.
    await Future<void>.delayed(const Duration(milliseconds: 900));
  }

  Future<void> gate(int value) =>
      send(data.commands.parameterCommand(0, 0, formatParamValueKey(value)));
  try {
    await send(data.commands.moduleOff(0));
    final noise = await capture.capture(
      input,
      seconds: 4,
      onTick: (s) =>
          progress('Mute the strings; do not play · baseline · $s s'),
    );
    if (!noise.rmsDbfs.isFinite || noise.rmsDbfs < -90) {
      throw StateError(
        'Noise is below the reliable measuring range; keep the existing gate',
      );
    }
    if (noise.samplePeakDbfs > -25) {
      throw StateError(
        'Signal is too loud for idle noise. Mute strings and turn backing tracks off.',
      );
    }
    await send(data.commands.moduleOn(0));
    var low = 0, high = 100;
    int? candidate;
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      await gate(mid);
      final sample = await capture.capture(
        input,
        seconds: 3,
        onTick: (s) => progress('Keep strings muted · Gate $mid · $s s'),
      );
      if (sample.rmsDbfs <= noise.rmsDbfs - 12) {
        candidate = mid;
        high = mid - 1;
      } else {
        low = mid + 1;
      }
    }
    if (candidate == null) {
      throw StateError(
        'Gate cannot suppress this noise reliably. Check routing or downstream noise sources.',
      );
    }
    await gate(candidate);
    // 再量一次，避免瞬間安靜讓二分搜尋選到無法維持的門檻。
    final check = await capture.capture(
      input,
      seconds: 4,
      onTick: (s) => progress('Verifying noise reduction · $s s'),
    );
    if (check.rmsDbfs > noise.rmsDbfs - 12) {
      throw StateError(
        'Noise is unstable; keep the original gate and measure again',
      );
    }
    accepted = true;
    ref.read(presetModifiedProvider.notifier).state = true;
    return 'Gate candidate $candidate (was $threshold), measured ${math.min(99, noise.rmsDbfs - check.rmsDbfs).toStringAsFixed(1)} dB idle reduction. Audition soft notes and sustain before Save.';
  } finally {
    if (!accepted) {
      await gate(threshold.round());
      await send(
        original.moduleStates['NR'] == true
            ? data.commands.moduleOn(0)
            : data.commands.moduleOff(0),
      );
      ref.read(presetModifiedProvider.notifier).state = dirty;
    }
    await refreshDecodedState(ref);
    ref.read(presetLoadingProvider.notifier).state = false;
  }
}
