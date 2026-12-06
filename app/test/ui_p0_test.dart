import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/preset_manager.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/state/preset_storage.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/preset_rail.dart';
import 'package:sonicmaster/ui/preset_range_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';
import 'package:sonicmaster/ui/top_bar.dart';

import 'support/page_harness.dart';
import 'support/silent_transport.dart';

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

  testWidgets(
    'Hide is a browser filter; loop activation is explicit and persistent',
    (tester) async {
      final container = await pumpPage(
        tester,
        size: const Size(960, 640),
        isConnected: false,
      );
      await tester.pumpAndSettle();
      showPresetRangeDialog(tester.element(find.byType(PresetRail)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '1-10');
      final toggles = find.byType(SonicToggle);
      await tester.tap(toggles.at(1));
      await tester.pumpAndSettle();
      // Changes stay local until Apply; Hide never implicitly enables looping.
      expect(container.read(hideUnusedPresetsProvider), isFalse);
      expect(container.read(useSetlistProvider), isFalse);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(container.read(hideUnusedPresetsProvider), isTrue);
      final stored = PresetStorage(
        await SharedPreferences.getInstance(),
      ).read();
      expect(stored['hideUnused'], isTrue);
      expect(stored['useSetlist'], isFalse);
      expect(container.read(useSetlistProvider), isFalse);
      showPresetRangeDialog(tester.element(find.byType(PresetRail)));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SonicToggle).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(container.read(useSetlistProvider), isTrue);
      expect(
        container.read(activeSetlistProvider),
        List.generate(10, (i) => i + 1),
      );
      expect(container.read(hideUnusedPresetsProvider), isTrue);
      final reopened = PresetStorage(
        await SharedPreferences.getInstance(),
      ).read();
      expect(reopened['hideUnused'], isTrue);
      expect(reopened['useSetlist'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('隱藏非連續槽位後仍能拖曳，確認視窗只列受影響的實體槽', (tester) async {
    await pumpPage(
      tester,
      size: const Size(1280, 800),
      names: {
        for (final n in [1, 3, 7]) PresetRef(.user, n): 'Tone $n',
      },
      overrides: [
        hideUnusedPresetsProvider.overrideWith((_) => true),
        useSetlistProvider.overrideWith((_) => true),
        activeSetlistProvider.overrideWith((_) => [1, 3, 7]),
      ],
    );
    expect(find.byKey(const ValueKey('slot-grip-2')), findsNothing);
    final source = find.byKey(const ValueKey('slot-grip-1'));
    final target = find.byKey(const ValueKey('slot-grip-7'));
    final gesture = await tester.startGesture(tester.getCenter(source));
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump();
    await gesture.moveTo(tester.getBottomLeft(target) + const Offset(10, -5));
    await tester.pump();
    expect(find.byKey(const ValueKey('slot-insert-7')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Move User preset'), findsOneWidget);
    expect(find.textContaining('3 device slots will change'), findsOneWidget);
    expect(find.textContaining('hidden slots stay unchanged'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await pumpPastAckTimeout(tester);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Unconfirmed CFW keeps Save locked before a hardware preset write',
    (tester) async {
      final container = await pumpPage(
        tester,
        size: const Size(1280, 800),
        overrides: [
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
          presetModifiedProvider.overrideWith((_) => true),
        ],
      );
      final save = tester.widget<SonicIconButton>(
        find
            .ancestor(
              of: find.descendant(
                of: find.byType(TopBar),
                matching: find.byIcon(Icons.save),
              ),
              matching: find.byType(SonicIconButton),
            )
            .first,
      );
      expect(save.onPressed, isNull);
      expect(container.read(presetLoadingProvider), isFalse);
      final grip = tester.widget<Draggable<PresetRef>>(
        find.ancestor(
          of: find.byKey(const ValueKey('slot-grip-1')),
          matching: find.byType(Draggable<PresetRef>),
        ),
      );
      expect(grip.maxSimultaneousDrags, 0);
      expect(tester.takeException(), isNull);
    },
  );
  for (final size in [
    const Size(1280, 800),
    const Size(960, 640),
    const Size(1440, 900),
  ]) {
    testWidgets('Preset Manager 首次開啟與每個分頁的 Close 在 $size 完整可達', (tester) async {
      await pumpPage(tester, size: size, isConnected: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.folder_copy_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(PresetManagerDialog), findsOneWidget);
      expect(find.text('Library'), findsNothing);
      expect(find.text('Setlist'), findsNothing);
      for (final action in ['Recovery / Restore', 'Back to Hardware']) {
        final close = find.widgetWithText(SonicButton, 'Close');
        expect(tester.getRect(close).bottom, lessThanOrEqualTo(size.height));
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is SonicIconButton && w.label == action,
          ),
        );
        await tester.pumpAndSettle();
        expect(close.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: action);
      }
      await tester.tap(find.widgetWithText(SonicButton, 'Close'));
      await tester.pumpAndSettle();
      expect(find.byType(PresetManagerDialog), findsNothing);
    });
  }
}
