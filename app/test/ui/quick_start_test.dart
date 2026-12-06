import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/state/connection_prefs.dart';
import 'package:sonicmaster/ui/quick_start.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../support/page_harness.dart';

void main() {
  for (final viewport in const [Size(1280, 800), Size(568, 320)]) {
    testWidgets(
      'first launch tutorial fits and can be dismissed at $viewport',
      (tester) async {
        final app = await pumpPage(
          tester,
          size: viewport,
          isConnected: false,
          showQuickStart: true,
        );
        final guide = find.byType(QuickStart);
        expect(guide, findsOneWidget);
        expect(find.text('Green · On'), findsOneWidget);
        expect(
          find.widgetWithText(SonicButton, 'Choose a device').hitTestable(),
          findsOneWidget,
        );
        final done = find.widgetWithText(SonicButton, 'Got it');
        expect(done.hitTestable(), findsOneWidget);
        await tester.tap(done);
        await tester.pumpAndSettle();
        expect(guide, findsNothing);
        expect(find.text('No device connected'), findsOneWidget);
        expect(app.read(connectionPrefsProvider).quickStartDismissed, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Quick start remains available from Settings', (tester) async {
    await pumpPage(tester, size: const Size(568, 320), isConnected: false);
    expect(find.byType(QuickStart), findsNothing);
    await tester.tap(find.bySemanticsLabel('Settings and open source credits'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SonicButton, 'Quick start'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickStart), findsOneWidget);
    expect(find.text('Dark · Bypass'), findsOneWidget);
    final done = find.widgetWithText(SonicButton, 'Got it');
    expect(done.hitTestable(), findsOneWidget);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(SonicButton, 'Close').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
