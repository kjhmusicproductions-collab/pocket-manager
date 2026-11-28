import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/model/data_assets.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/preset_providers.dart';

class _Transport implements Transport {
  @override
  Future<void> connect({String? target}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Stream<bool>? connectionEvents() => null;
  @override
  Stream<Uint8List> rawPackets() => const Stream.empty();
  @override
  Future<void> sendFrame(String frameHex) async {}
}

class _Service extends DeviceService {
  _Service(this.data) : super(_Transport());
  final DataAssets data;
  int volume = 60;
  bool acceptsWrites = true;
  final frames = <String>[];
  @override
  Future<String?> requestGlobalSettings({
    Duration timeout = const Duration(seconds: 1),
  }) async {
    final payload = List.filled(400, '0');
    final encoded =
        '0${(volume >> 4).toRadixString(16)}0${(volume & 15).toRadixString(16)}';
    for (var i = 0; i < 4; i++) {
      payload[100 + i] = encoded[i];
    }
    return '0123456789${payload.join()}F7';
  }

  @override
  Future<void> sendFrame(String frameHex) async {
    frames.add(frameHex);
    if (acceptsWrites) {
      for (var n = 0; n <= 100; n++) {
        if (frameHex == data.commands.globalCommand('globalVolume', n)) {
          volume = n;
        }
      }
    }
  }
}

void main() {
  for (final accepted in [true, false]) {
    testWidgets(
      'Master lock prevents UI edits and verifies physical restoration: $accepted',
      (tester) async {
        final data = (await tester.runAsync(DataAssets.load))!;
        final service = _Service(data)..acceptsWrites = accepted;
        final container = ProviderContainer(
          overrides: [
            deviceServiceProvider.overrideWith((_) => service),
            dataAssetsProvider.overrideWith((_) => data),
            connectionStateProvider.overrideWith((_) => true),
          ],
        );
        addTearDown(container.dispose);
        late WidgetRef ref;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (_, value, _) {
                ref = value;
                return const SizedBox();
              },
            ),
          ),
        );
        await container.read(dataAssetsProvider.future);
        await toggleMasterVolumeLock(ref);
        expect(container.read(masterVolumeLockProvider)?.volume, 60);
        await setGlobalVolume(ref, 100);
        expect(service.frames, isEmpty);
        service.volume = 90; // physical knob movement
        await pollGlobalSettings(ref);
        expect(service.frames, [
          data.commands.globalCommand('globalVolume', 60),
        ]);
        expect(container.read(globalVolumeProvider), accepted ? 60 : 90);
        expect(container.read(masterVolumeLockProvider) != null, accepted);
        container.read(connectionStateProvider.notifier).state = false;
        expect(container.read(masterVolumeLockProvider), isNull);
        await pollGlobalSettings(ref);
        expect(
          service.frames,
          hasLength(1),
        ); // No stale lock write after disconnect.
      },
    );
  }
}
