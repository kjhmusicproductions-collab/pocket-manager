import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sonicmaster/model/preset_bundle.dart';
import 'package:sonicmaster/state/original_assets.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/ui/app_footer.dart';
import 'package:sonicmaster/ui/hover_tips.dart';
import 'package:sonicmaster/ui/preset_backup_dialog.dart';
import 'package:sonicmaster/ui/preset_export_dialog.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../support/page_harness.dart';

void main() {
  testWidgets(
    'help stays in footer, expires after 10 seconds and clears on exit',
    (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'Pocket Manager',
        packageName: 'test',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      final tips = HoverTipController();
      addTearDown(tips.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: HoverTipHost(
            controller: tips,
            child: Column(
              children: [
                const SonicTip(
                  message: 'Drag the grip to reorder',
                  child: SizedBox(key: Key('target'), width: 60, height: 60),
                ),
                AppFooter(status: 'Backup exported', tips: tips),
              ],
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 500));
      await mouse.moveTo(tester.getCenter(find.byKey(const Key('target'))));
      await tester.pump(const Duration(milliseconds: 650));
      expect(
        find.descendant(
          of: find.byType(AppFooter),
          matching: find.text('Drag the grip to reorder'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TooltipVisibility>(find.byType(TooltipVisibility).last)
            .visible,
        isFalse,
      );
      expect(find.text('Backup exported'), findsOneWidget);
      expect(find.byKey(const Key('activity-marble')), findsOneWidget);
      final glass = tester.widget<SonicSurface>(
        find.descendant(
          of: find.byType(AppFooter),
          matching: find.byType(SonicSurface),
        ),
      );
      expect(glass.frosted, isTrue);
      await tester.pump(const Duration(milliseconds: 9350));
      expect(tips.value, isNull);
      await mouse.moveTo(const Offset(700, 500));
      await mouse.moveTo(tester.getCenter(find.byKey(const Key('target'))));
      await tester.pump(const Duration(milliseconds: 650));
      expect(tips.value, isNotNull);
      await mouse.moveTo(const Offset(700, 500));
      expect(tips.value, isNull);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'long errors remain readable and long original filenames never hide Backup actions',
    (tester) async {
      const longStatus =
          'Hardware write incomplete. The recovery backup is retained and reconnection is required before trying again. The parameter readback differed from the saved snapshot. Please review every affected slot before recovery.';
      final files = {
        for (var n = 0; n < 5; n++)
          416 + n: BundleAsset(
            name: 'QA_${n}_${'Long-original-impulse-response-name-' * 3}.wav',
            bytes: Uint8List.fromList([0]),
            effectId: 416 + n,
          ),
      };
      await pumpPage(
        tester,
        size: const Size(960, 640),
        isConnected: false,
        overrides: [
          originalAssetsProvider.overrideWith((_) => files),
          presetLoadStatusProvider.overrideWith((_) => longStatus),
        ],
      );
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pumpAndSettle();
      expect(find.text(longStatus).last, findsOneWidget);
      expect(find.text('Close').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      showPresetBackupDialog(tester.element(find.byType(AppFooter)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final close = find.text('Close');
      expect(close.hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text(files.values.last.name));
      await tester.pumpAndSettle();
      expect(find.text(files.values.last.name).hitTestable(), findsOneWidget);
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(close);
      await tester.pumpAndSettle();
    },
  );

  for (final size in const [Size(1280, 720), Size(960, 640)]) {
    testWidgets('first-open Export, Backup and feedback actions fit at $size', (
      tester,
    ) async {
      await pumpPage(tester, size: size, isConnected: false);
      final context = tester.element(find.byType(AppFooter));
      for (final dialog in [
        const PresetExportDialog(),
        const PresetBackupDialog(),
        const PresetManagerDialog(initialTab: 'Setlist'),
      ]) {
        showSonicDialog<void>(context: context, builder: (_) => dialog);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final close = find.text('Close').last;
        final rect = tester.getRect(close);
        expect(rect.bottom, lessThan(size.height));
        expect(close.hitTestable(), findsOneWidget);
        await tester.tap(close);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Feedback'));
      await tester.pumpAndSettle();
      expect(find.text('Copy feedback').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });
  }
}
