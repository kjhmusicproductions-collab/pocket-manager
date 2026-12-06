import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/model/preset_ref.dart';
import 'package:sonicmaster/state/preset_manager.dart';
import 'package:sonicmaster/ui/global_settings_dialog.dart';
import 'package:sonicmaster/ui/preset_manager_dialog.dart';
import 'package:sonicmaster/ui/preset_range_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';
import 'package:sonicmaster/ui/top_bar.dart';

import '../support/page_harness.dart';

void main() {
  for (final size in const [Size(960, 640), Size(1280, 800), Size(1440, 900)]) {
    testWidgets('toolbar centered and ordered at $size', (tester) async {
      await pumpPage(
        tester,
        size: size,
        names: {const PresetRef(.user, 1): 'WWWWWWWWWW'},
      );
      expect(
        tester.getCenter(find.byKey(const ValueKey('preset-toolbar'))).dx,
        size.width / 2,
      );
      final controls = [
        Icons.folder_copy_outlined,
        Icons.chevron_left,
        Icons.chevron_right,
        Icons.edit_outlined,
        Icons.save,
      ];
      final positions = controls
          .map(
            (icon) => tester
                .getCenter(
                  find.descendant(
                    of: find.byType(TopBar),
                    matching: find.byIcon(icon),
                  ),
                )
                .dx,
          )
          .toList();
      expect(positions, orderedEquals([...positions]..sort()));
      expect(
        find.descendant(
          of: find.byType(TopBar),
          matching: find.byIcon(Icons.playlist_play_outlined),
        ),
        findsNothing,
      );
      expect(
        tester
            .getCenter(
              find.descendant(
                of: find.byType(TopBar),
                matching: find.text('WWWWWWWWWW'),
              ),
            )
            .dx,
        greaterThan(positions[1]),
      );
      expect(
        tester
            .getCenter(
              find.descendant(
                of: find.byType(TopBar),
                matching: find.text('WWWWWWWWWW'),
              ),
            )
            .dx,
        lessThan(positions[2]),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.settings_outlined)).dx,
        lessThan(tester.getCenter(find.text('Disconnect')).dx),
      );
      expect(tester.takeException(), isNull);
    });
  }
  for (final size in const [
    Size(320, 568),
    Size(568, 320),
    Size(852, 393),
    Size(768, 1024),
    Size(1024, 768),
    Size(960, 640),
    Size(1280, 800),
  ]) {
    testWidgets('first openings and expanded content fit at $size', (
      tester,
    ) async {
      await pumpPage(tester, size: size, isConnected: false);
      final context = tester.element(find.byType(TopBar));
      showPresetRangeDialog(context);
      await tester.pumpAndSettle();
      expect(find.text('Apply').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      showPresetManager(context);
      await tester.pumpAndSettle();
      expect(find.text('Close').hitTestable(), findsOneWidget);
      final range = find.widgetWithText(SonicIconButton, 'Setlist Range');
      expect(range.hitTestable(), findsOneWidget);
      await tester.tap(range);
      await tester.pumpAndSettle();
      final rangeDialog = find.byType(PresetRangeDialog);
      expect(rangeDialog, findsOneWidget);
      expect(find.text('Apply').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(rangeDialog, findsNothing);
      expect(find.byType(PresetManagerDialog), findsOneWidget);
      await tester.ensureVisible(
        find.text('Slot tools · Duplicate / Initialize'),
      );
      expect(
        find.text('Slot tools · Duplicate / Initialize').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('Slot tools · Duplicate / Initialize'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Initialize P11'));
      expect(find.text('Initialize P11').hitTestable(), findsOneWidget);
      expect(find.text('Close').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('Hide slot tools'));
      await tester.tap(find.text('Hide slot tools'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Local preset copies'));
      await tester.tap(find.text('Local preset copies'));
      await tester.pumpAndSettle();
      expect(find.text('Batch import JSON'), findsOneWidget);
      expect(find.text('Close').hitTestable(), findsOneWidget);
      await tester.tap(find.byIcon(Icons.restore_page_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Recovery'), findsOneWidget);
      expect(find.text('Close').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      showSonicDialog<void>(
        context: context,
        builder: (_) => const GlobalSettingsDialog(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Close').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('About Pocket Manager'));
      await tester.pumpAndSettle();
      expect(find.text('About Pocket Manager').hitTestable(), findsOneWidget);
      expect(find.text('Close').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });
  }
  testWidgets('invalid range cannot overwrite persisted configuration', (
    tester,
  ) async {
    final container = await pumpPage(
      tester,
      size: const Size(960, 640),
      isConnected: false,
    );
    final original = container.read(activeSetlistProvider);
    showPresetRangeDialog(tester.element(find.byType(TopBar)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '1,51');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.byType(PresetRangeDialog), findsOneWidget);
    expect(container.read(activeSetlistProvider), original);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
