import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_model.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/model/data_assets.dart';
import 'package:sonicmaster/model/decoded_preset_state.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/protocol/cfw_live_frames.dart';
import 'package:sonicmaster/protocol/preset_field_frame.dart';
import 'package:sonicmaster/state/clone_upload.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/hardware_sync.dart';
import 'package:sonicmaster/state/ir_upload.dart';
import 'package:sonicmaster/state/preset_manager.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/state/preset_storage.dart';
import 'package:sonicmaster/ui/chain_view.dart';
import 'package:sonicmaster/ui/led_button.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/preset_range_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../fixtures/preset_state_dumps.dart';
import '../support/page_harness.dart';

class _NoopTransport implements Transport {
  @override
  Stream<Uint8List> rawPackets() => const Stream<Uint8List>.empty();
  @override
  Future<void> connect({String? target}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Stream<bool>? connectionEvents() => null;
  @override
  Future<void> sendFrame(String frameHex) async {}
}

class _SpyService extends DeviceService {
  _SpyService() : super(_NoopTransport());
  final sent = <String>[];
  @override
  Future<void> sendFrame(String frameHex) async => sent.add(frameHex);
  @override
  Future<bool> sendAndAwaitAck(
    String frameHex, {
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    sent.add(frameHex);
    return true;
  }

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async => u01StateDump;

  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async => '8080F00001000100000006010204030001000000000000F7';
}

Future<WidgetRef> _ref(WidgetTester tester, ProviderContainer container) async {
  late WidgetRef result;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (_, ref, _) {
          result = ref;
          return const SizedBox();
        },
      ),
    ),
  );
  return result;
}

void main() {
  test('CFW allows live controls but not complete preset writes', () {
    expect(
      supportsConnectedLiveControl(FirmwareProfile.pocketMasterCfw),
      isTrue,
    );
    expect(canWriteCompletePreset(FirmwareProfile.pocketMasterCfw), isFalse);
    expect(supportsConnectedLiveControl(FirmwareProfile.unconfirmed), isTrue);
    expect(canWriteCompletePreset(FirmwareProfile.unconfirmed), isFalse);
    expect(canWriteStockAssetSlots(FirmwareProfile.unconfirmed), isFalse);
  });

  testWidgets('CFW 1.1.5 edits live parameters and keeps Save As blocked', (
    tester,
  ) async {
    final service = _SpyService();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [
        firmwareProfileProvider.overrideWith((_) => .pocketMasterCfw),
        detectedCfwVersionProvider.overrideWith((_) => '1.1.5'),
        deviceModelOverrideProvider.overrideWith(
          (_) => DeviceModel.pocketMaster,
        ),
        deviceServiceProvider.overrideWithValue(service),
      ],
    );
    final ref = await _ref(tester, container);
    await setParameter(ref, 0, 0, 35);
    await setPresetVolume(ref, 54);
    await setPresetBpm(ref, 130);
    final data = container.read(dataAssetsProvider).requireValue;
    expect(service.sent.take(3), [
      data.commands.parameterCommand(0, 0, '35'),
      data.commands.globalCommand('presetVolume', 54),
      PresetFieldFrame.build(field: PresetFieldFrame.bpmField, value: 130),
    ]);
    final changed = setEffectType(ref, 4, 426);
    await tester.pump(const Duration(milliseconds: 310));
    await changed;
    expect(service.sent.last, cfw115EffectFrames[4]![426]);
    expect(await savePreset(ref, 2, 'Test'), isFalse);
    final sent = service.sent.length;
    container.read(detectedCfwVersionProvider.notifier).state = '1.1.4';
    container.read(confirmedCfwVersionProvider.notifier).state = '1.1.5';
    await setPresetVolume(ref, 55);
    expect(service.sent, hasLength(sent));
  });

  testWidgets('CFW asset writes are rejected before any transport packet', (
    tester,
  ) async {
    final service = _SpyService();
    final container = ProviderContainer(
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.pocketMasterCfw,
        ),
      ],
    );
    addTearDown(container.dispose);
    final ref = await _ref(tester, container);
    await expectLater(
      uploadIr(ref, slot: 0, bytes: Uint8List(0), fileName: 'test.wav'),
      throwsA(isA<Exception>()),
    );
    await expectLater(
      convertAndUploadClone(ref, slot: 0, namJson: '{}', fileName: 'test.nam'),
      throwsA(isA<Exception>()),
    );
    expect(service.sent, isEmpty);
  });

  testWidgets(
    'unconfirmed firmware can persist loop settings from Preset Manager',
    (tester) async {
      final container = await pumpPage(
        tester,
        size: const Size(1280, 800),
        overrides: [
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.unconfirmed,
          ),
        ],
      );
      showPresetManager(tester.element(find.byType(ChainView)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SonicIconButton, 'Setlist Range'));
      await tester.pumpAndSettle();
      final loop = find
          .descendant(
            of: find.byType(PresetRangeDialog),
            matching: find.byType(SonicToggle),
          )
          .first;
      await tester.tap(loop);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SonicButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(container.read(useSetlistProvider), isTrue);
      expect(
        (await container.read(
          presetStorageProvider.future,
        )).read()['useSetlist'],
        isTrue,
      );
      expect(
        canWriteCompletePreset(container.read(firmwareProfileProvider)),
        isFalse,
      );
    },
  );

  testWidgets('unconfirmed firmware still allows connected block bypass', (
    tester,
  ) async {
    final service = _SpyService();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.unconfirmed,
        ),
      ],
    );
    final led = find
        .descendant(
          of: find.byType(ChainView),
          matching: find.byType(LedButton),
        )
        .at(2);
    expect(tester.widget<LedButton>(led).onTap, isNotNull);
    await tester.tap(led);
    await tester.pump();
    final data = await container.read(dataAssetsProvider.future);
    expect(service.sent, [data.commands.moduleOff(2)]);
    expect(
      container.read(currentPresetStateProvider)!.moduleStates['DRV'],
      isFalse,
    );
  });

  testWidgets('unconfirmed firmware can apply range and hide preferences', (
    tester,
  ) async {
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.unconfirmed,
        ),
      ],
    );
    final context = tester.element(find.byType(ChainView));
    showPresetRangeDialog(context);
    await tester.pumpAndSettle();
    final toggles = find.descendant(
      of: find.byType(PresetRangeDialog),
      matching: find.byType(SonicToggle),
    );
    await tester.tap(toggles.at(0));
    await tester.pump();
    await tester.tap(toggles.at(1));
    await tester.pump();
    await tester.tap(find.widgetWithText(SonicButton, 'Apply'));
    await tester.pumpAndSettle();
    expect(container.read(useSetlistProvider), isTrue);
    expect(container.read(hideUnusedPresetsProvider), isTrue);
    expect(
      container.read(activeSetlistProvider),
      List.generate(10, (i) => i + 1),
    );
    expect(find.byType(PresetRangeDialog), findsNothing);
  });

  testWidgets('CFW bypass sends only the live module frame', (tester) async {
    final data = (await tester.runAsync(DataAssets.load))!;
    final service = _SpyService();
    final container = ProviderContainer(
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        dataAssetsProvider.overrideWith((_) => data),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.pocketMasterCfw,
        ),
        connectionStateProvider.overrideWith((_) => true),
      ],
    );
    addTearDown(container.dispose);
    final ref = await _ref(tester, container);
    container
        .read(currentPresetStateProvider.notifier)
        .state = DecodedPresetState(
      isCloneMode: false,
      presetVolume: 50,
      presetBpm: 120,
      moduleStates: const {'DRV': false},
      chainOrder: const [],
      footswitchFs1Mask: 0,
      footswitchFs2Mask: 0,
    );

    await toggleModule(ref, 2, true);

    expect(service.sent, [data.commands.moduleOn(2)]);
    expect(
      container.read(currentPresetStateProvider)!.moduleStates['DRV'],
      isTrue,
    );
    expect(container.read(presetModifiedProvider), isTrue);
    service.sent.clear();
    container.read(connectionStateProvider.notifier).state = false;
    await toggleModule(ref, 2, false);
    expect(service.sent, isEmpty);
  });

  testWidgets('CFW chain bypass is clickable and sends the off frame', (
    tester,
  ) async {
    final service = _SpyService();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.pocketMasterCfw,
        ),
      ],
    );
    final led = find
        .descendant(
          of: find.byType(ChainView),
          matching: find.byType(LedButton),
        )
        .at(2);
    expect(tester.widget<LedButton>(led).onTap, isNotNull);
    await tester.tap(led);
    await tester.pump();
    final data = await container.read(dataAssetsProvider.future);
    expect(service.sent, [data.commands.moduleOff(2)]);
    expect(
      container.read(currentPresetStateProvider)!.moduleStates['DRV'],
      isFalse,
    );
  });

  testWidgets('CFW app-connected loop redirects a physical next step', (
    tester,
  ) async {
    final data = (await tester.runAsync(DataAssets.load))!;
    final service = _SpyService();
    final container = ProviderContainer(
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        dataAssetsProvider.overrideWith((_) => data),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.pocketMasterCfw,
        ),
        connectionStateProvider.overrideWith((_) => true),
        useSetlistProvider.overrideWith((_) => true),
        activeSetlistProvider.overrideWith((_) => [1]),
      ],
    );
    addTearDown(container.dispose);
    final ref = await _ref(tester, container);
    container.read(currentPresetProvider.notifier).state = const PresetRef(
      .user,
      1,
    );

    await pollSetlistSelection(ref);
    await tester.pump();

    expect(service.sent, [data.commands.presetSelect(.user, 1)]);
    expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
  });
}
