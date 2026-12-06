import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:record/record.dart';

import '../audio/measurement_capture.dart';
import '../device/firmware_profile.dart';
import '../model/smart_gain.dart';
import '../state/device_providers.dart';
import '../state/file_download.dart';
import '../state/preset_providers.dart';
import '../state/smart_gain_match.dart';
import '../state/smart_gain_providers.dart' show measurementContext;
import '../theme/app_text.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';

Future<void> showSmartGainDialog(BuildContext context) => showSonicDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => const SmartGainDialog(),
);

class SmartGainDialog extends HookConsumerWidget {
  const SmartGainDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capture = useMemoized(MeasurementCapture.new);
    final devices = useState<List<InputDevice>>(const []);
    final input = useState<InputDevice?>(null);
    final manualTarget = useTextEditingController();
    final targetText = useValueListenable(manualTarget).text.trim();
    final busy = useState(false);
    final message = useState<String?>(null);
    final first = useState<GainTake?>(null);
    final second = useState<GainTake?>(null);
    final reference = ref.watch(smartGainTargetTakeProvider);
    final preset = ref.watch(currentPresetProvider);
    final connected = ref.watch(connectionStateProvider);
    final loading = ref.watch(presetLoadingProvider);
    final firmware = ref.watch(firmwareProfileProvider);
    ref.watch(globalVolumeProvider);
    final device = input.value;
    final setup = device == null ? null : measurementContext(ref, device);
    final matchesSetup =
        reference != null &&
        reference.setup == setup &&
        identical(reference.service, ref.read(deviceServiceProvider)) &&
        reference.epoch == ref.read(deviceServiceProvider).connectionEpoch;
    final typedTarget = double.tryParse(targetText);
    final target = targetText.isEmpty
        ? (matchesSetup ? reference.audio.lufs : null)
        : (typedTarget != null &&
                  typedTarget.isFinite &&
                  typedTarget >= -60 &&
                  typedTarget <= 0
              ? typedTarget
              : null);
    final currentTake = second.value ?? first.value;
    final validTake =
        currentTake != null &&
        currentTake.preset == preset &&
        currentTake.setup == setup &&
        identical(currentTake.service, ref.read(deviceServiceProvider)) &&
        currentTake.epoch == ref.read(deviceServiceProvider).connectionEpoch;
    final advice = validTake && target != null
        ? adviseGain(targetLufs: target, measured: currentTake.audio)
        : null;
    final savedCalibration = ref.watch(smartGainCalibrationProvider);
    final calibration =
        validTake &&
            savedCalibration != null &&
            calibrationCovers(savedCalibration, currentTake)
        ? savedCalibration
        : null;
    final nextVolume = calibration != null && target != null
        ? matchedPresetVolume(
            volume: currentTake!.volume,
            audio: currentTake.audio,
            targetLufs: target,
            slope: calibration.slope,
            measuredSpan: (calibration.first.volume - calibration.second.volume)
                .abs(),
          )
        : null;
    final ready =
        !busy.value &&
        !loading &&
        connected &&
        device != null &&
        preset != null;

    useEffect(
      () =>
          () => unawaited(capture.dispose()),
      [capture],
    );

    Future<void> run(Future<String> Function() action) async {
      busy.value = true;
      capture.reset();
      try {
        final result = await action();
        if (context.mounted) message.value = result;
      } catch (error) {
        if (context.mounted) {
          message.value = error is StateError
              ? error.message
              : error.toString();
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    void progress(String status) {
      if (context.mounted) message.value = status;
    }

    void clearTakes() {
      first.value = null;
      second.value = null;
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 630,
        isScrollable: false,
        child: SizedBox(
          height: math.min(625, MediaQuery.sizeOf(context).height - 84),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Smart Gain', style: AppText.dialogTitle),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Use the pedal’s processed USB input (WET). Keep Master Volume and input gain fixed. Replay the same DI through re-amp, or repeat the same phrase.',
                        style: AppText.uiHint,
                      ),
                      const SizedBox(height: 8),
                      if (devices.value.isEmpty)
                        SonicButton(
                          label: 'Choose audio input',
                          onPressed: busy.value
                              ? null
                              : () => run(() async {
                                  final available = await capture.devices();
                                  if (available.isEmpty) {
                                    throw StateError('No audio input found');
                                  }
                                  devices.value = available;
                                  input.value = available.first;
                                  return 'Select the processed USB audio input.';
                                }),
                        )
                      else
                        SonicDropdown<String>(
                          value: device!.id,
                          isEnabled: !busy.value,
                          items: [
                            for (final item in devices.value)
                              (value: item.id, label: item.label),
                          ],
                          onChanged: (id) {
                            input.value = devices.value.firstWhere(
                              (item) => item.id == id,
                            );
                            clearTakes();
                          },
                        ),
                      const SizedBox(height: 16),
                      const Text('Loudness target', style: AppText.inputLabel),
                      const SizedBox(height: 5),
                      SonicField(
                        controller: manualTarget,
                        hintText: 'Optional target in LUFS, e.g. -22',
                        keyboardType: numericKeyboardType(isSigned: true),
                      ),
                      const SizedBox(height: 6),
                      if (matchesSetup)
                        Text(
                          'Reference ${reference.preset.label} · ${reference.audio.lufs!.toStringAsFixed(1)} LUFS',
                          style: AppText.uiHint,
                        )
                      else
                        const Text(
                          'Measure one reference preset, or enter a target from −60 to 0 LUFS.',
                          style: AppText.uiHint,
                        ),
                      const SizedBox(height: 8),
                      SonicButton(
                        label:
                            'Use ${preset?.label ?? 'current preset'} as reference',
                        onPressed: ready
                            ? () => run(() async {
                                final take = await measureGainTake(
                                  ref,
                                  capture,
                                  device,
                                  progress,
                                );
                                if (!context.mounted) return '';
                                ref
                                        .read(
                                          smartGainTargetTakeProvider.notifier,
                                        )
                                        .state =
                                    take;
                                manualTarget.clear();
                                clearTakes();
                                return 'Reference captured. Select another preset to match it.';
                              })
                            : null,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Preset Volume · ${preset?.label ?? 'select a preset'}',
                        style: AppText.inputLabel,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SonicButton(
                            label: 'Measure current · 8 s',
                            isAccent: true,
                            onPressed: ready && target != null
                                ? () => run(() async {
                                    clearTakes();
                                    final take = await measureGainTake(
                                      ref,
                                      capture,
                                      device,
                                      progress,
                                    );
                                    if (context.mounted) first.value = take;
                                    return 'Measurement captured.';
                                  })
                                : null,
                          ),
                          if (validTake &&
                              advice != null &&
                              advice.recommendedDb.abs() > 0.7)
                            SonicButton(
                              label: 'Measure second level · 8 s',
                              onPressed: ready
                                  ? () => run(() async {
                                      second.value = null;
                                      final take = await measureGainTake(
                                        ref,
                                        capture,
                                        device,
                                        progress,
                                      );
                                      if (!sameGainTone(first.value!, take)) {
                                        throw StateError(
                                          'The preset or tone changed. Measure the first level again.',
                                        );
                                      }
                                      if (take.volume == first.value!.volume) {
                                        throw StateError(
                                          'Change Preset Volume on the pedal before the second take.',
                                        );
                                      }
                                      final baseline = first.value!;
                                      final slope = measuredVolumeSlope(
                                        baseline: baseline.audio,
                                        baselineVolume: baseline.volume,
                                        calibration: take.audio,
                                        calibrationVolume: take.volume,
                                      );
                                      if (context.mounted) {
                                        second.value = take;
                                        ref
                                            .read(
                                              smartGainCalibrationProvider
                                                  .notifier,
                                            )
                                            .state = (
                                          first: baseline,
                                          second: take,
                                          slope: slope,
                                        );
                                      }
                                      return 'Second level captured.';
                                    })
                                  : null,
                            ),
                        ],
                      ),
                      if (validTake && advice != null) ...[
                        const SizedBox(height: 10),
                        SonicSurface(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${advice.measuredLufs.toStringAsFixed(1)} LUFS → target ${target!.toStringAsFixed(1)} LUFS',
                                style: AppText.dialogBody,
                              ),
                              Text(
                                'RMS ${currentTake.audio.rmsDbfs.toStringAsFixed(1)} dBFS · peak ${currentTake.audio.samplePeakDbfs.toStringAsFixed(1)} dBFS',
                                style: AppText.uiHint,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                nextVolume != null &&
                                        nextVolume != currentTake.volume
                                    ? 'Suggested Preset Volume ${currentTake.volume} → $nextVolume'
                                    : advice.recommendedDb.abs() <= 0.7
                                    ? (advice.peakLimited
                                          ? 'Peak headroom is too low to boost. Try a lower target.'
                                          : 'Keep the current volume.')
                                    : nextVolume == currentTake.volume
                                    ? 'The next volume step is out of range or exceeds peak headroom.'
                                    : 'Suggested change ${advice.recommendedDb >= 0 ? '+' : ''}${advice.recommendedDb.toStringAsFixed(1)} dB',
                                style: AppText.dialogBody,
                              ),
                              if (nextVolume == null &&
                                  advice.recommendedDb.abs() > 0.7)
                                Text(
                                  'On the pedal, ${first.value!.volume >= 10 ? 'lower' : 'raise'} Preset Volume by 5–10 points from ${first.value!.volume}. Replay the same performance with the same tone and scene.',
                                  style: AppText.uiHint,
                                ),
                              if (calibration != null &&
                                  calibration.second.preset != preset)
                                Text(
                                  'Using the volume calibration from ${calibration.second.preset.label}. Remeasure after applying to check the result.',
                                  style: AppText.uiHint,
                                ),
                              if (nextVolume != null &&
                                  nextVolume != currentTake.volume)
                                Text(
                                  firmware == FirmwareProfile.unconfirmed
                                      ? 'Confirm firmware in Settings to apply, or set the suggested value on the pedal.'
                                      : 'Apply changes the live preset. Audition or measure again, then save on ${firmware == FirmwareProfile.pocketMasterCfw ? 'the pedal' : 'the pedal or in Pocket Manager'} if it sounds right.',
                                  style: AppText.uiHint,
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (message.value != null) ...[
                        const SizedBox(height: 10),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            message.value!,
                            style: AppText.dialogBody,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (busy.value)
                    SonicButton(
                      label: 'Stop recording',
                      onPressed: capture.cancel,
                    ),
                  if (!busy.value &&
                      nextVolume != null &&
                      currentTake != null &&
                      nextVolume != currentTake.volume)
                    SonicButton(
                      label: 'Apply volume $nextVolume',
                      isAccent: true,
                      onPressed:
                          ready && firmware != FirmwareProfile.unconfirmed
                          ? () => run(() async {
                              await applyGainVolume(
                                ref,
                                device,
                                currentTake,
                                nextVolume,
                              );
                              if (context.mounted) clearTakes();
                              return 'Preset Volume $nextVolume verified. Audition or remeasure before saving.';
                            })
                          : null,
                    ),
                  if (!busy.value && (validTake || matchesSetup))
                    SonicButton(
                      label: 'Export measurements',
                      onPressed: () => run(() async {
                        await saveBytesFile(
                          fileName: 'PocketManager_smart_gain.json',
                          bytes: utf8.encode(
                            jsonEncode({
                              'format': 'pocket-manager-smart-gain',
                              'version': 1,
                              'targetLufs': target,
                              for (final (label, take) in [
                                ('reference', matchesSetup ? reference : null),
                                ('current', validTake ? first.value : null),
                                ('second', validTake ? second.value : null),
                              ])
                                if (take != null)
                                  label: {
                                    'preset': take.preset.label,
                                    'volume': take.volume,
                                    ...take.audio.toJson(),
                                  },
                              'suggestedVolume': ?nextVolume,
                            }),
                          ),
                          extensions: const ['json'],
                        );
                        return 'Measurement export finished.';
                      }),
                    ),
                  SonicButton(
                    label: 'Close',
                    onPressed: busy.value ? null : () => Navigator.pop(context),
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
