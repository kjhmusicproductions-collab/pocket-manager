import 'dart:ui' show Tristate;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/main.dart';
import 'package:sonicmaster/ui/sonic_field.dart';

void main() {
  group('numericKeyboardType', () {
    test('an unsigned value gets the decimal number pad everywhere', () {
      const pad = TextInputType.numberWithOptions(decimal: true);

      expect(numericKeyboardType(isSigned: false, isWeb: false), pad);
      expect(numericKeyboardType(isSigned: false, isWeb: true), pad);
    });

    test('a signed value gets a signed number pad natively', () {
      expect(
        numericKeyboardType(isSigned: true, isWeb: false),
        const TextInputType.numberWithOptions(signed: true, decimal: true),
      );
    });

    test('a signed value gets the full keyboard on the web', () {
      // The web engine drops `signed`; the text keyboard always has '-'.
      expect(
        numericKeyboardType(isSigned: true, isWeb: true),
        TextInputType.text,
      );
    });
  });

  testWidgets('the field hands its entry options to the EditableText', (
    tester,
  ) async {
    final controller = TextEditingController(text: '12');

    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: SonicField(
          controller: controller,
          selectAllOnFocus: true,
          autocorrect: false,
          enableSuggestions: false,
        ),
      ),
    );

    final editable = tester.widget<EditableText>(find.byType(EditableText));

    expect(editable.selectAllOnFocus, isTrue);
    expect(editable.autocorrect, isFalse);
    expect(editable.enableSuggestions, isFalse);
  });

  testWidgets('by default the field keeps the SDK\'s entry behaviour', (
    tester,
  ) async {
    final controller = TextEditingController();

    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: SonicField(controller: controller),
      ),
    );

    final editable = tester.widget<EditableText>(find.byType(EditableText));

    expect(editable.selectAllOnFocus, isFalse); // the android default
    expect(editable.autocorrect, isTrue);
    expect(editable.enableSuggestions, isTrue);
  });
  testWidgets('mouse clicks position the caret and dragging selects text', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = TextEditingController(text: '0123456789');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: SonicMasterApp(
          home: Center(
            child: SizedBox(
              width: 320,
              child: SonicField(
                controller: controller,
                selectAllOnFocus: false,
                style: const TextStyle(fontSize: 20, fontFamily: 'Ahem'),
              ),
            ),
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(EditableText)).flagsCollection.isEnabled,
      Tristate.isTrue,
    );
    final start =
        tester.getTopLeft(find.byType(EditableText)) + const Offset(1, 10);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: start);
    await mouse.down(start + const Offset(40, 0));
    await mouse.up();
    await tester.pump();
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.baseOffset, inInclusiveRange(1, 3));
    await tester.pump(const Duration(milliseconds: 500));
    await mouse.down(start + const Offset(140, 0));
    await mouse.up();
    await tester.pump();
    expect(controller.selection.baseOffset, greaterThan(4));
    await tester.pump(const Duration(milliseconds: 500));
    await mouse.down(start + const Offset(20, 0));
    await mouse.moveTo(start + const Offset(120, 0));
    await mouse.up();
    await tester.pump();
    expect(controller.selection.isCollapsed, isFalse);
    expect(
      controller.selection.textInside(controller.text).length,
      inInclusiveRange(4, 6),
    );
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}
