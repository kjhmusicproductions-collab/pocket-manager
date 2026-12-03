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
import '../state/smart_gain_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

Future<void> showSmartGainDialog(BuildContext context) => showSonicDialog<void>(
  context: context,
  builder: (_) => const SmartGainDialog(),
);

class SmartGainDialog extends HookConsumerWidget {
  const SmartGainDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capture = useMemoized(MeasurementCapture.new);
    final devices = useState<List<InputDevice>>(const []);
    final selected = useState<InputDevice?>(null);
    final busy = useState(false);
    final message = useState(
      'Connect Pocket Master USB audio, choose its processed input and turn backing tracks off.',
    );
    final refs = ref.watch(smartGainReferencesProvider);
    final current = ref.watch(currentPresetProvider);
    final connected = ref.watch(connectionStateProvider);
    final loading = ref.watch(presetLoadingProvider);
    final firmware = ref.watch(firmwareProfileProvider);
    const writePreview = bool.fromEnvironment('SMART_GAIN_PREVIEW');
    final canTryWrite = writePreview && canWriteCompletePreset(firmware);
    final isReference = current?.bank == .user && current!.number <= 10;
    final keys = refs.values.map((r) => r.contextKey).toSet();
    final validSetup =
        selected.value != null &&
        keys.length == 1 &&
        keys.single == measurementContext(ref, selected.value!);
    final complete =
        List.generate(10, (i) => i + 1).every(refs.containsKey) && validSetup;
    final target = complete
        ? referenceMedian({
            for (final e in refs.entries) e.key: e.value.measurement,
          })
        : null;
    useEffect(
      () =>
          () => unawaited(capture.dispose()),
      const [],
    );

    Future<void> run(Future<String> Function() action) async {
      busy.value = true;
      capture.reset();
      try {
        message.value = await action();
      } catch (e) {
        message.value = e.toString();
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    void progress(String value) {
      if (context.mounted) message.value = value;
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        maxWidth: 650,
        isScrollable: false,
        child: SizedBox(
          height: math.min(640, MediaQuery.sizeOf(context).height - 100),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      const Text('Smart Gain', style: AppText.dialogTitle),
                      const SizedBox(height: 8),
                      const Text(
                        'Measure the actual wet output, then compare each patch with your P01–P10 reference.',
                        style: AppText.dialogBody,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        firmware == FirmwareProfile.pocketMasterCfw
                            ? 'CFW mode · measurements and advice only. No preset, gate or firmware value is written.'
                            : 'Set USB REC to WET and keep backing tracks off. This is audio analysis, not a firmware feature.',
                        style: AppText.uiHint.copyWith(color: Palette.info),
                      ),
                      const SizedBox(height: 12),
                      const Text('1 · Audio input', style: AppText.inputLabel),
                      const SizedBox(height: 6),
                      if (devices.value.isNotEmpty)
                        SonicDropdown<String>(
                          value: selected.value?.id ?? devices.value.first.id,
                          width: 440,
                          isEnabled: !busy.value,
                          items: [
                            for (final device in devices.value)
                              (value: device.id, label: device.label),
                          ],
                          onChanged: (id) => selected.value = devices.value
                              .firstWhere((d) => d.id == id),
                        ),
                      const SizedBox(height: 6),
                      SonicButton(
                        label: 'Choose audio input',
                        onPressed: busy.value
                            ? null
                            : () => run(() async {
                                devices.value = await capture.devices();
                                if (devices.value.isEmpty) {
                                  throw StateError('No audio input found');
                                }
                                selected.value = devices.value.first;
                                return 'Select the Pocket Master processed USB input. Keep interface gain and master level fixed for all measurements.';
                              }),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '2 · P01–P10 reference · ${refs.length}/10',
                        style: AppText.inputLabel,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var n = 1; n <= 10; n++)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: refs.containsKey(n)
                                      ? Palette.accent
                                      : Palette.railBorder,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'P${n.toString().padLeft(2, '0')} ${refs[n]?.measurement.lufs?.toStringAsFixed(1) ?? '—'}',
                                style: AppText.inputHint,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Close this panel to select each saved reference slot, then record the same 10-second phrase. The reference presets are never adjusted by Smart Gain.',
                        style: AppText.inputHint,
                      ),
                      const SizedBox(height: 6),
                      SonicButton(
                        label:
                            'Measure ${isReference ? current.label : 'reference'} · 10 s',
                        onPressed:
                            !busy.value &&
                                !loading &&
                                connected &&
                                isReference &&
                                selected.value != null &&
                                !ref.watch(presetModifiedProvider)
                            ? () => run(() async {
                                await measureReference(
                                  ref,
                                  capture,
                                  selected.value!,
                                  progress,
                                );
                                return 'Reference measured. Repeat for the other P01–P10 presets.';
                              })
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        target == null
                            ? '3 · Complete references to set the target'
                            : '3 · Reference target ${target.toStringAsFixed(1)} LUFS',
                        style: AppText.inputLabel,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Play the same phrase on the current preset. The dB suggestion respects 3 dB of sample-peak headroom. It does not guess a 0–100 knob setting.',
                        style: AppText.inputHint,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          SonicButton(
                            label: 'Analyze current · 8 s',
                            isAccent: true,
                            onPressed:
                                !busy.value &&
                                    !loading &&
                                    connected &&
                                    current != null &&
                                    complete
                                ? () => run(() async {
                                    final advice = await analyzeCurrentGain(
                                      ref,
                                      capture,
                                      selected.value!,
                                      progress,
                                    );
                                    final db = advice.recommendedDb;
                                    final direction = db > 0.05
                                        ? 'raise'
                                        : db < -0.05
                                        ? 'lower'
                                        : 'keep';
                                    return 'Measured ${advice.measuredLufs.toStringAsFixed(1)} LUFS · target ${advice.targetLufs.toStringAsFixed(1)} LUFS. '
                                        '${direction == 'keep' ? 'Keep the current level' : 'Consider $direction by ${db.abs().toStringAsFixed(1)} dB'}'
                                        '${advice.peakLimited ? ' (limited by peak headroom)' : ''}. '
                                        'Adjust in a complete firmware editor, then measure again.';
                                  })
                                : null,
                          ),
                          if (canTryWrite) ...[
                            SonicButton(
                              label: 'Auto Level',
                              onPressed:
                                  !busy.value &&
                                      !loading &&
                                      connected &&
                                      !isReference &&
                                      current != null &&
                                      complete
                                  ? () => run(
                                      () => autoLevelCurrent(
                                        ref,
                                        capture,
                                        selected.value!,
                                        progress,
                                      ),
                                    )
                                  : null,
                            ),
                            SonicButton(
                              label: 'Auto Gate · muted strings',
                              onPressed:
                                  !busy.value &&
                                      !loading &&
                                      connected &&
                                      !isReference &&
                                      current != null &&
                                      selected.value != null
                                  ? () => run(
                                      () => autoGateCurrent(
                                        ref,
                                        capture,
                                        selected.value!,
                                        progress,
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(message.value, style: AppText.dialogBody),
                      const SizedBox(height: 6),
                      const Text(
                        'LUFS: gated K-weighted loudness · RMS: average level · Peak: sample dBFS (not true peak). Changes are limited and re-measured; no compression or EQ is applied.',
                        style: AppText.inputHint,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (busy.value)
                    SonicButton(
                      label: 'Stop & restore',
                      onPressed: capture.cancel,
                    ),
                  SonicButton(
                    label: 'Export measurements',
                    onPressed: busy.value || refs.isEmpty
                        ? null
                        : () => run(() async {
                            final path = await saveBytesFile(
                              fileName: 'PocketManager_reference_P01-P10.json',
                              bytes: utf8.encode(
                                const JsonEncoder.withIndent('  ').convert({
                                  'format': 'tonedock-reference',
                                  'version': 1,
                                  'targetLufs': target,
                                  'slots': {
                                    for (final e in refs.entries)
                                      e.key.toString(): {
                                        'measurement': e.value.measurement
                                            .toJson(),
                                        'setup': e.value.contextKey,
                                        if (e.value.presetJson != null)
                                          'stockPreset': jsonDecode(
                                            e.value.presetJson!,
                                          ),
                                      },
                                  },
                                }),
                              ),
                              extensions: const ['json'],
                            );
                            return path == null
                                ? 'Export cancelled'
                                : 'Measurements exported to $path';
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
