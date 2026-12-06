import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/model/smart_gain.dart';
import 'package:sonicmaster/protocol/preset_state_decoder.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/state/smart_gain_match.dart';
import 'package:sonicmaster/state/smart_gain_providers.dart';

import '../fixtures/preset_state_dumps.dart';
import '../support/test_assets.dart';

class _Transport implements Transport {
  @override
  Future<void> connect({String? target}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Stream<Uint8List> rawPackets() => const Stream<Uint8List>.empty();
  @override
  Stream<bool>? connectionEvents() => null;
  @override
  Future<void> sendFrame(String frameHex) async {}
}

class _VolumePedal extends DeviceService {
  _VolumePedal() : super(_Transport());
  final sent = <String>[];
  String dump = u01StateDump;
  bool slotChanged = false;
  bool accept = true;

  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async =>
      '8080F0000100010000000601020403000${slotChanged ? '1' : '0'}00000000000000F7';

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async => dump;

  @override
  Future<void> sendFrame(String frameHex) async {
    sent.add(frameHex);
    if (accept) {
      const marker = '01020000040000';
      final index = dump.indexOf(marker, 30) + marker.length;
      dump = dump.replaceRange(index, index + 8, '04060000');
    }
  }
}

void main() {
  final data = loadTestDataAssets();
  test('readback uses the real volume field and rejects a missing one', () {
    expect(
      parseGainReadback(u01StateDump).volume,
      PresetStateDecoder(data.modules).decode(u01StateDump)!.presetVolume,
    );
    expect(
      () => parseGainReadback(
        u01StateDump.replaceFirst('01020000040000', '00000000000000'),
      ),
      throwsStateError,
    );
  });

  for (final (slotChanged, accept) in [
    (false, true),
    (false, false),
    (true, true),
  ]) {
    testWidgets(
      'live volume verifies readback (changed slot=$slotChanged, accepts=$accept)',
      (tester) async {
        final pedal = _VolumePedal()
          ..slotChanged = slotChanged
          ..accept = accept;
        final container = ProviderContainer(
          overrides: [
            dataAssetsProvider.overrideWith((_) => data),
            connectionStateProvider.overrideWith((_) => true),
            deviceServiceProvider.overrideWith((_) => pedal),
            firmwareProfileProvider.overrideWith(
              (_) => FirmwareProfile.pocketMasterCfw,
            ),
            currentPresetProvider.overrideWith(
              (_) => const PresetRef(.user, 1),
            ),
            currentPresetStateProvider.overrideWith(
              (_) => PresetStateDecoder(data.modules).decode(u01StateDump),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(dataAssetsProvider.future);
        late WidgetRef ref;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (_, widgetRef, _) {
                ref = widgetRef;
                return const SizedBox();
              },
            ),
          ),
        );
        const input = InputDevice(id: 'wet', label: 'Wet USB');
        final before = parseGainReadback(pedal.dump);
        final take = (
          preset: const PresetRef(.user, 1),
          service: pedal as Object,
          epoch: pedal.connectionEpoch,
          setup: measurementContext(ref, input),
          tone: before.tone,
          volume: before.volume,
          audio: const LoudnessMeasurement(
            lufs: -24,
            rmsDbfs: -25,
            samplePeakDbfs: -10,
            seconds: 8,
          ),
        );
        if (slotChanged || !accept) {
          await expectLater(
            applyGainVolume(ref, input, take, 70),
            throwsStateError,
          );
          expect(
            container.read(currentPresetStateProvider)!.presetVolume,
            before.volume,
          );
        } else {
          await applyGainVolume(ref, input, take, 70);
          expect(container.read(currentPresetStateProvider)!.presetVolume, 70);
          expect(container.read(presetModifiedProvider), isTrue);
        }
        expect(
          pedal.sent,
          slotChanged
              ? isEmpty
              : [data.commands.globalCommand('presetVolume', 70)],
        );
        expect(container.read(presetLoadingProvider), isFalse);
      },
    );
  }
}
