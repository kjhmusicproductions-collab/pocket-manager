import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/preset_rail.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import 'support/page_harness.dart';

void main() {
  testWidgets('只有右側把手能啟動拖曳，移動時顯示插入線且放開先顯示實體移動確認', (tester) async {
    await pumpPage(
      tester,
      size: const Size(1280, 800),
      names: {for (var n = 1; n <= 50; n++) PresetRef(.user, n): 'Tone $n'},
    );
    await tester.pumpAndSettle();
    final grip = find.byKey(const ValueKey('slot-grip-1'));
    final dest = find.byKey(const ValueKey('slot-grip-4'));
    final gesture = await tester.startGesture(tester.getCenter(grip));
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump();
    await gesture.moveTo(tester.getTopLeft(dest) + const Offset(10, 5));
    await tester.pump();
    expect(find.byKey(const ValueKey('slot-insert-3')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Move User preset'), findsOneWidget);
    expect(find.textContaining('other presets shift'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
  testWidgets('名稱區上下拖不會變成整列拖曳，雙擊會原地改名，Escape 取消', (tester) async {
    await pumpPage(
      tester,
      size: const Size(1280, 800),
      names: {const PresetRef(.user, 1): 'Clean'},
    );
    await tester.pumpAndSettle();
    final name = find.descendant(
      of: find.byType(PresetChipColumn),
      matching: find.text('Clean'),
    );
    await tester.drag(name, const Offset(0, 50));
    await tester.pump();
    expect(find.byKey(const ValueKey('slot-insert-1')), findsNothing);
    await tester.tap(name);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(name);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PresetChipColumn),
        matching: find.byType(EditableText),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PresetChipColumn),
        matching: find.byType(EditableText),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(1280, 800),
    const Size(960, 640),
    const Size(1440, 900),
  ]) {
    testWidgets('Preset Manager 首次開啟與每個分頁的 Close 在 $size 完整可達', (tester) async {
      await pumpPage(tester, size: size, isConnected: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.library_music));
      await tester.pumpAndSettle();
      expect(find.byType(PresetManagerDialog), findsOneWidget);
      for (final tab in [
        'Hardware',
        'Library',
        'Recovery',
        'Setlist',
        'Credits',
      ]) {
        await tester.tap(find.widgetWithText(SonicButton, tab));
        await tester.pumpAndSettle();
        final close = find.widgetWithText(SonicButton, 'Close');
        final bounds = tester.getRect(close);
        expect(bounds.top, greaterThanOrEqualTo(0));
        expect(bounds.bottom, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tester.tap(find.widgetWithText(SonicButton, 'Close'));
      await tester.pumpAndSettle();
      expect(find.byType(PresetManagerDialog), findsNothing);
    });
  }
}
