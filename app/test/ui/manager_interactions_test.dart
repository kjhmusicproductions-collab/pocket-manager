import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/device/transport.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/model/preset_setlist.dart';
import 'package:sonicmaster/protocol/inbound_message.dart';
import 'package:sonicmaster/state/cfw_performance.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/hardware_sync.dart';
import 'package:sonicmaster/state/preset_manager.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/ui/knob_control.dart';
import 'package:sonicmaster/ui/preset_quick_picker.dart';
import 'package:sonicmaster/ui/slot_exchange_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';
import 'package:sonicmaster/ui/top_bar.dart';

import '../fixtures/preset_state_dumps.dart';
import '../support/page_harness.dart';

class _Transport implements Transport {
  @override
  Future<void> connect({String? target}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Stream<Uint8List> rawPackets() => const Stream.empty();
  @override
  Stream<bool>? connectionEvents() => null;
  @override
  Future<void> sendFrame(String frameHex) async {}
}

class _Service extends DeviceService {
  _Service() : super(_Transport());
  final frames = <String>[];
  bool ack = true;
  bool reportPresetIndex = true;
  int indexReads = 0;
  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async {
    indexReads++;
    if (!reportPresetIndex) return null;
    return '8080F0000100010000000601020403000A00000000000000F7';
  }

  @override
  Future<void> sendFrame(String frameHex) async {
    frames.add(frameHex);
  }

  @override
  Future<bool> sendAndAwaitAck(
    String frameHex, {
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    frames.add(frameHex);
    return ack;
  }

  @override
  Future<String?> requestStateDump({
    Duration timeout = const Duration(seconds: 1),
  }) async => u01StateDump;
}

void main() {
  testWidgets(
    'Central picker shows the setlist in order and loads the chosen slot',
    (tester) async {
      final service = _Service()..reportPresetIndex = false;
      final container = await pumpPage(
        tester,
        size: const Size(1280, 800),
        overrides: [
          deviceServiceProvider.overrideWith((_) => service),
          useSetlistProvider.overrideWith((_) => true),
          activeSetlistProvider.overrideWith((_) => [7, 1, 10]),
        ],
      );
      await tester.tap(find.bySemanticsLabel(RegExp('Choose preset · P01')));
      await tester.pumpAndSettle();
      final picker = find.byType(PresetQuickPicker);
      final choices = find.descendant(
        of: picker,
        matching: find.byType(SonicButton),
      );
      expect(tester.widgetList<SonicButton>(choices).map((b) => b.label), [
        'P07',
        'P01: Clean',
        'P10',
      ]);
      await tester.tap(find.widgetWithText(SonicButton, 'P10'));
      await tester.pumpAndSettle();
      final data = await container.read(dataAssetsProvider.future);
      expect(service.frames, [data.commands.presetSelect(.user, 10)]);
      expect(container.read(currentPresetProvider), const PresetRef(.user, 10));
    },
  );

  testWidgets(
    'CFW picker sends one documented Scene command and resets on reconnect',
    (tester) async {
      final service = _Service();
      final container = await pumpPage(
        tester,
        size: const Size(768, 1024),
        overrides: [
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
          deviceServiceProvider.overrideWithValue(service),
        ],
      );
      container.read(cfwMidiSetupProvider.notifier).state = (
        device: service,
        epoch: service.connectionEpoch,
        channel: 3,
      );
      await tester.tap(find.bySemanticsLabel(RegExp('Choose preset · P01')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(SonicButton, 'Scene 1'));
      await tester.pumpAndSettle();
      expect(service.frames, ['8080B2527F']);
      expect(container.read(presetModifiedProvider), isFalse);
      expect(
        container.read(presetLoadStatusProvider),
        contains('Sent Scene 1'),
      );
      await tester.tap(find.bySemanticsLabel('Close preset picker'));
      await tester.pumpAndSettle();
      service.invalidateConnection();
      container.read(connectionStateProvider.notifier).state = false;
      await tester.pump();
      container.read(connectionStateProvider.notifier).state = true;
      await tester.pump();
      expect(container.read(cfwPerformanceChannelProvider), isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('preset name and menu chevron share a compact centered control', (
    tester,
  ) async {
    await pumpPage(tester, size: const Size(1440, 900));
    final well = find.byKey(const ValueKey('current-preset-well'));
    final title = find.descendant(of: well, matching: find.text('Clean'));
    final chevron = find.descendant(
      of: well,
      matching: find.byIcon(Icons.expand_more),
    );
    expect(
      tester.getRect(chevron).left - tester.getRect(title).right,
      lessThan(10),
    );
    await tester.tap(find.bySemanticsLabel(RegExp('Choose preset · P01')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(PresetQuickPicker)).dy,
      greaterThan(tester.getRect(find.byType(TopBar)).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'When looping is off the compact picker can search the Factory bank',
    (tester) async {
      final container = await pumpPage(
        tester,
        size: const Size(568, 320),
        overrides: [hideUnusedPresetsProvider.overrideWith((_) => true)],
      );
      await tester.tap(find.bySemanticsLabel(RegExp('Choose preset · P01')));
      await tester.pumpAndSettle();
      final picker = find.byType(PresetQuickPicker);
      await tester.tap(
        find.descendant(of: picker, matching: find.text('FACTORY')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(EditableText)),
        'F50',
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SonicButton, 'F50').hitTestable(),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Close preset picker').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel('Close preset picker'));
      await tester.pumpAndSettle();
      expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
    },
  );

  test('本體 Next 10→11 導回01、Previous 01→50 導回10，也支援跨 bank 與跳過空槽', () {
    final slots = List.generate(10, (i) => i + 1);
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 10),
        const PresetRef(.user, 11),
      ),
      const PresetRef(.user, 1),
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 1),
        const PresetRef(.user, 50),
      ),
      const PresetRef(.user, 10),
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 1),
        const PresetRef(.factory, 50),
      ),
      const PresetRef(.user, 10),
    );
    expect(
      redirectedHardwareSetlistStep(
        [1, 3, 7],
        const PresetRef(.user, 3),
        const PresetRef(.user, 4),
      ),
      const PresetRef(.user, 7),
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 11),
        const PresetRef(.user, 12),
      ),
      const PresetRef(.user, 1),
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 25),
        const PresetRef(.user, 24),
      ),
      const PresetRef(.user, 10),
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 3),
        const PresetRef(.user, 24),
      ),
      isNull,
    );
    expect(
      redirectedHardwareSetlistStep(
        slots,
        const PresetRef(.user, 3),
        const PresetRef(.user, 4),
      ),
      isNull,
    );
  });
  for (final polled in [true, false]) {
    for (final ack in [true, false]) {
      testWidgets('本體通知/查詢 polled=$polled 送出 P01，ACK=$ack 不偽稱同步', (
        tester,
      ) async {
        final service = _Service()..ack = ack;
        final container = await pumpPage(
          tester,
          size: const Size(1280, 800),
          current: const PresetRef(.user, 10),
          overrides: [
            deviceServiceProvider.overrideWith((_) => service),
            useSetlistProvider.overrideWith((_) => true),
          ],
        );
        late WidgetRef widgetRef;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, _) {
                widgetRef = ref;
                return const SizedBox();
              },
            ),
          ),
        );
        if (polled) {
          await pollSetlistSelection(widgetRef);
          expect(service.indexReads, 1);
        } else {
          handleHardwareSync(
            widgetRef,
            InboundMessage.classify(
              '8080F0000100010000000601020403000A00000000000000F7',
            ),
          );
        }
        await tester.pump();
        await tester.pump();
        final data = await container.read(dataAssetsProvider.future);
        expect(service.frames, [data.commands.presetSelect(.user, 1)]);
        expect(
          container.read(currentPresetProvider),
          ack ? const PresetRef(.user, 1) : isNull,
        );
        expect(
          container.read(presetLoadStatusProvider),
          contains(ack ? 'redirected' : 'not acknowledged'),
        );
        expect(container.read(presetLoadingProvider), isFalse);
      });
    }
  }
  testWidgets('CFW connected range redirects the physical next step', (
    tester,
  ) async {
    final service = _Service();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      current: const PresetRef(.user, 10),
      overrides: [
        deviceServiceProvider.overrideWith((_) => service),
        firmwareProfileProvider.overrideWith(
          (_) => FirmwareProfile.pocketMasterCfw,
        ),
        useSetlistProvider.overrideWith((_) => true),
      ],
    );
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    await pollSetlistSelection(widgetRef);
    await tester.pump();
    await tester.pump();
    final data = await container.read(dataAssetsProvider.future);
    expect(service.indexReads, 1);
    expect(service.frames, [data.commands.presetSelect(.user, 1)]);
    expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
    expect(container.read(useSetlistProvider), isTrue);
  });
  testWidgets(
    'Top-bar Next wraps the active setlist and preserves the unsaved guard',
    (tester) async {
      final service = _Service()..reportPresetIndex = false;
      final container = await pumpPage(
        tester,
        size: const Size(1280, 800),
        current: const PresetRef(.user, 10),
        overrides: [
          deviceServiceProvider.overrideWith((_) => service),
          useSetlistProvider.overrideWith((_) => true),
        ],
      );
      final next = find.byWidgetPredicate(
        (w) => w is SonicIconButton && w.label == 'Next preset',
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
      final data = await container.read(dataAssetsProvider.future);
      expect(service.frames, [data.commands.presetSelect(.user, 1)]);
      service.frames.clear();
      container.read(presetModifiedProvider.notifier).state = true;
      await tester.pump();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(service.frames, isEmpty);
      expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
    },
  );
  testWidgets('Hover + Space 只切換模組一次，輸入文字時不誤觸', (tester) async {
    final service = _Service();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [deviceServiceProvider.overrideWith((_) => service)],
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('module-hover-AMP'))),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(
      container.read(currentPresetStateProvider)!.moduleStates['AMP'],
      isFalse,
    );
    expect(service.frames, hasLength(1));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    final threshold = find.byWidgetPredicate(
      (widget) => widget is KnobControl && widget.label == 'THRE',
    );
    await tester.tap(find.descendant(of: threshold, matching: find.text('50')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.descendant(of: threshold, matching: find.byType(EditableText)),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(service.frames, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await mouse.removePointer();
  });
  testWidgets('數值單擊輸入，Option-click 用載入值且不依賴按住 Option 到延遲結束', (tester) async {
    final changed = <num>[];
    await tester.pumpWidget(
      MaterialApp(
        home: KnobControl(
          value: 88,
          resetValue: 37,
          min: 0,
          max: 100,
          step: 1,
          label: 'Threshold',
          onChanged: changed.add,
        ),
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.tap(find.text('88'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump(const Duration(milliseconds: 350));
    expect(changed, [37]);
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('88'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(find.byType(EditableText), '42');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(changed.last, 42);
  });
  testWidgets('左上鉛筆只開 Rename，不切換 preset 或送出裝置命令', (tester) async {
    final service = _Service();
    final container = await pumpPage(
      tester,
      size: const Size(1280, 800),
      overrides: [deviceServiceProvider.overrideWith((_) => service)],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(PresetRenameDialog), findsOneWidget);
    expect(service.frames, isEmpty);
    expect(container.read(currentPresetProvider), const PresetRef(.user, 1));
    await tester.tap(find.widgetWithText(SonicButton, 'Cancel'));
    await tester.pumpAndSettle();
  });
  testWidgets('工具列 Manager 在左、Save 在 Rename 右側，齒輪在右側', (tester) async {
    await pumpPage(tester, size: const Size(1280, 800));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.file_upload), findsNothing);
    expect(find.byIcon(Icons.file_download), findsNothing);
    expect(
      tester.getCenter(find.byIcon(Icons.folder_copy_outlined)).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.save)).dx),
    );
    expect(
      tester.getCenter(find.byIcon(Icons.edit_outlined)).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.save)).dx),
    );
    expect(
      tester.getCenter(find.byIcon(Icons.settings_outlined)).dx,
      lessThan(tester.getCenter(find.text('Disconnect')).dx),
    );
    await tester.tap(find.byIcon(Icons.folder_copy_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.file_open_outlined), findsOneWidget);
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    await tester.tap(find.widgetWithText(SonicButton, 'Close'));
    await tester.pumpAndSettle();
  });
  testWidgets('旋鈕雙擊可直接輸入，不殘留拖曳計時器', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: KnobControl(
          value: 50,
          min: 0,
          max: 100,
          step: 1,
          label: 'Test',
          onChanged: (_) {},
        ),
      ),
    );
    final dial = find.byKey(const Key('knob'));
    await tester.tap(dial, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(dial, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(find.byType(EditableText), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });
  testWidgets('Reduce motion 會停止等待動畫', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SonicSpinner(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });
}
