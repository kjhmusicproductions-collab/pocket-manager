import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/ui/preset_browser_page.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/smart_gain_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../support/page_harness.dart';

void main() {
  for (final size in const [Size(1280, 800), Size(960, 640), Size(568, 320)]) {
    testWidgets('CFW Smart Gain first open keeps Close reachable at $size', (
      tester,
    ) async {
      await pumpPage(
        tester,
        size: size,
        overrides: [
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
        ],
      );
      unawaited(
        showSmartGainDialog(tester.element(find.byType(PresetBrowserPage))),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('processed USB input'), findsOneWidget);
      expect(find.text('Measure current · 8 s'), findsOneWidget);
      expect(find.text('Auto Level'), findsNothing);
      final close = find.widgetWithText(SonicButton, 'Close');
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getRect(close).bottom, lessThan(size.height));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in const [Size(1280, 800), Size(568, 320)]) {
    testWidgets('CFW media guidance and manager Close fit at $size', (
      tester,
    ) async {
      await pumpPage(
        tester,
        size: size,
        overrides: [
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
        ],
      );
      unawaited(
        showPresetManager(tester.element(find.byType(PresetBrowserPage))),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('IR & Clone slots'));
      await tester.pump();
      expect(find.text('Browse TONE3000 ↗'), findsOneWidget);
      final ir = find.widgetWithText(SonicButton, 'IR · 10');
      await tester.ensureVisible(ir);
      await tester.tap(ir);
      await tester.pumpAndSettle();
      final tenth = find.text('IR 10 · Name unavailable');
      await tester.ensureVisible(tenth);
      expect(tenth.hitTestable(), findsOneWidget);
      final close = find.widgetWithText(SonicButton, 'Close').last;
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getRect(close).bottom, lessThan(size.height));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
