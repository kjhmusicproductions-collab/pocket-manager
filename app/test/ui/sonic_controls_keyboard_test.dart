import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/ui/global_settings_dialog.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

void main() {
  testWidgets(
    'Enter activates Settings controls without changing other buttons',
    (tester) async {
      final triggered = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          shortcuts: {
            ...WidgetsApp.defaultShortcuts,
            const SingleActivator(LogicalKeyboardKey.enter):
                const ButtonActivateIntent(),
          },
          home: Column(
            children: [
              SettingsButtonShortcuts(
                child: SonicButton(
                  label: 'Check for Updates',
                  onPressed: () => triggered.add('check'),
                ),
              ),
              SettingsButtonShortcuts(
                child: SonicIconButton(
                  icon: Icons.settings_outlined,
                  label: 'Settings',
                  onPressed: () => triggered.add('settings'),
                ),
              ),
              SonicButton(
                label: 'Unrelated button',
                onPressed: () => triggered.add('unrelated'),
              ),
            ],
          ),
        ),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);

      expect(triggered, ['check', 'settings']);
    },
  );
}
