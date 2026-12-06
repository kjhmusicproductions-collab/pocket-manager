import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_service.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/model/preset_bundle.dart';
import 'package:sonicmaster/protocol/cfw_asset_frames.dart';
import 'package:sonicmaster/protocol/clo_codec.dart';
import 'package:sonicmaster/state/asset_library.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/names_providers.dart';
import 'package:sonicmaster/theme/app_colors.dart';
import 'package:sonicmaster/ui/preset_browser_page.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../support/page_harness.dart';
import '../support/silent_transport.dart';

const _name = 'British Boutique Capture Final';

class _Service extends DeviceService {
  _Service() : super(SilentTransport());

  String name = _name;
  Uint8List? uploaded;

  @override
  Future<String?> requestPresetIndex({
    Duration timeout = const Duration(seconds: 1),
  }) async => null;

  @override
  Future<String?> requestGlobalSettings({
    Duration timeout = const Duration(seconds: 1),
  }) async => null;

  @override
  Future<List<CfwAssetSlot>> readCfwAssetSlots(
    CfwAssetBank bank, {
    Duration timeout = const Duration(seconds: 2),
  }) async => [
    for (var slot = 1; slot <= CfwAssetFrames.slotCount; slot++)
      (slot: slot, occupied: slot == 10, name: slot == 10 ? name : ''),
  ];

  @override
  Future<List<CfwAssetSlot>> writeCfwAsset({
    required CfwAssetBank bank,
    required CfwAssetSlot expected,
    required String name,
    Uint8List? audio,
    void Function(String)? onProgress,
    Duration readTimeout = const Duration(seconds: 2),
    Duration ackTimeout = const Duration(milliseconds: 1200),
    Duration uploadCommitTimeout = const Duration(seconds: 8),
    Duration renameCommitTimeout = const Duration(seconds: 3),
  }) async {
    expect(bank, CfwAssetBank.clone);
    expect(expected, (slot: 10, occupied: true, name: _name));
    uploaded = audio;
    this.name = name;
    return readCfwAssetSlots(bank);
  }
}

void main() {
  for (final size in const [
    Size(1280, 800),
    Size(768, 1024),
    Size(320, 568),
    Size(568, 320),
  ]) {
    testWidgets('CFW manager can read and rename slot ten at $size', (
      tester,
    ) async {
      final service = _Service();
      final container = await pumpPage(
        tester,
        size: size,
        overrides: [
          deviceServiceProvider.overrideWithValue(service),
          transportKindProvider.overrideWith((_) => .ble),
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
          detectedCfwVersionProvider.overrideWith((_) => '1.1.5'),
        ],
      );
      unawaited(
        showPresetManager(tester.element(find.byType(PresetBrowserPage))),
      );
      await tester.pumpAndSettle();

      final irHeader = find.widgetWithText(SonicButton, 'IR · 10');
      final cloneHeader = find.widgetWithText(SonicButton, 'Clone · 10');
      expect(tester.widget<SonicButton>(irHeader).tint, Palette.ir);
      expect(tester.widget<SonicButton>(cloneHeader).tint, Palette.clone);
      final irRect = tester.getRect(irHeader);
      final cloneRect = tester.getRect(cloneHeader);
      if (size.width >= 768) {
        expect(irRect.top, cloneRect.top);
        expect(irRect.right, lessThan(cloneRect.left));
      } else {
        expect(irRect.bottom, lessThan(cloneRect.top));
        expect(find.text('IR 01 · Name unavailable'), findsNothing);
      }

      final bank = find.widgetWithText(SonicButton, 'Clone · 10');
      await tester.ensureVisible(bank);
      await tester.tap(bank);
      await tester.pumpAndSettle();
      final slot = find.widgetWithText(SonicButton, 'Clone 10 · $_name');
      await tester.ensureVisible(slot);
      expect(slot.hitTestable(), findsOneWidget);
      await tester.tap(slot);
      await tester.pumpAndSettle();
      final rename = find.widgetWithText(SonicButton, 'Rename on pedal');
      final upload = find.widgetWithText(SonicButton, 'Upload file');
      await tester.ensureVisible(upload);
      expect(upload.hitTestable(), findsOneWidget);
      await tester.ensureVisible(rename);
      expect(rename.hitTestable(), findsOneWidget);
      await tester.tap(rename);
      await tester.pumpAndSettle();

      final field = find.byType(EditableText).last;
      await tester.enterText(field, 'British Studio Lead');
      final apply = find.widgetWithText(SonicButton, 'Rename');
      expect(apply.hitTestable(), findsOneWidget);
      if (size.width == 1280) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      } else {
        await tester.tap(apply);
      }
      await tester.pumpAndSettle();

      expect(service.name, 'British Studio Lead');
      expect(container.read(userNamesProvider)[910], 'British Studio Lead');
      expect(service.uploaded, isNull);
      expect(find.text('Clone 10 · British Studio Lead'), findsOneWidget);
      expect(
        find.text('Clone 10 · British Studio Lead verified on pedal.'),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      final close = find.widgetWithText(SonicButton, 'Close').last;
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final trimmed in [false, true]) {
    testWidgets('CFW upload confirms overwrite with trim set to $trimmed', (
      tester,
    ) async {
      final service = _Service();
      final source = BundleAsset(
        name: 'British Studio Lead Capture Extended Export 2026.clo',
        bytes: CloCodec.encode(
          const CloProfile(
            biquad: [1, 0, 0, 0, 0],
            gains: [1, 1, 1, 1],
            arrayA: [1],
            arrayB: [1],
          ),
        ),
      );
      await pumpPage(
        tester,
        size: const Size(320, 568),
        overrides: [
          deviceServiceProvider.overrideWithValue(service),
          transportKindProvider.overrideWith((_) => .ble),
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
          confirmedCfwVersionProvider.overrideWith((_) => '1.1.5'),
          assetLibraryProvider.overrideWith((_) => {'Clone/10': source}),
        ],
      );
      unawaited(
        showPresetManager(tester.element(find.byType(PresetBrowserPage))),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Clone · 10',
        'Clone 10 · $_name',
        'Upload original',
      ]) {
        final button = find.widgetWithText(SonicButton, label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(service.uploaded, isNull);
      expect(find.textContaining('will replace “$_name”'), findsOneWidget);
      expect(find.text('Capture type unknown'), findsOneWidget);
      if (trimmed) {
        final lower = find.text('−8 dB');
        await tester.ensureVisible(lower);
        await tester.tap(lower);
        await tester.pumpAndSettle();
        final boost = find.text('+3 dB');
        await tester.ensureVisible(boost);
        await tester.tap(boost);
        await tester.pumpAndSettle();
        expect(find.text('Net trim · −5 dB'), findsOneWidget);
      }
      tester.view.viewInsets = const FakeViewPadding(bottom: 292);
      await tester.pumpAndSettle();
      final overwrite = find.widgetWithText(SonicButton, 'Overwrite');
      expect(overwrite.hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(overwrite);
      await tester.pumpAndSettle();
      expect(
        service.uploaded,
        CfwAssetFrames.clonePayload(source.bytes, trimDb: trimmed ? -5 : 0),
      );
      expect(find.textContaining('verified on pedal.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
