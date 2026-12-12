import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

void main() {
  testWidgets('Enter activates text and icon buttons with web shortcuts', (
    tester,
  ) async {
    final triggered = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ButtonActivateIntent(),
          },
          child: Column(
            children: [
              SonicButton(
                label: 'Check for Updates',
                onPressed: () => triggered.add('check'),
              ),
              SonicIconButton(
                icon: Icons.settings_outlined,
                label: 'Settings',
                onPressed: () => triggered.add('settings'),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);

    expect(triggered, ['check', 'settings']);
  });
}
