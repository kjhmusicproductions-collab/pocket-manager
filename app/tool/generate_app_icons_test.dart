import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Export original Pocket Manager SVG to install icons', (
    tester,
  ) async {
    await (FontLoader(
      'Barlow',
    )..addFont(rootBundle.load('assets/fonts/Barlow-Regular.ttf'))).load();
    for (final size in [64, 192, 512]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: size.toDouble(),
                height: size.toDouble(),
                child: ColoredBox(
                  color: size == 64
                      ? const Color(0x00000000)
                      : const Color(0xFF211F1D),
                  child: Padding(
                    padding: EdgeInsets.all(size * 0.2),
                    child: SvgPicture.asset('assets/images/pocket_manager.svg'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        if (size == 64) {
          File('web/favicon.png').writeAsBytesSync(bytes);
        } else {
          File('web/icons/Icon-$size.png').writeAsBytesSync(bytes);
          File('web/icons/Icon-maskable-$size.png').writeAsBytesSync(bytes);
        }
        image.dispose();
      });
    }
    tester.view.physicalSize = const Size(1200, 630);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shareKey = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: shareKey,
          child: Container(
            color: const Color(0xFF151514),
            padding: const EdgeInsets.all(80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 100,
                  height: 100,
                  child: SvgPicture.asset('assets/images/pocket_manager.svg'),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Pocket Manager',
                  style: TextStyle(
                    fontFamily: 'Barlow',
                    fontSize: 72,
                    color: Color(0xFFF2EDE2),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your presets. In order.',
                  style: TextStyle(
                    fontFamily: 'Barlow',
                    fontSize: 32,
                    color: Color(0xFFB8B2A6),
                  ),
                ),
                const SizedBox(height: 40),
                const Text(
                  'TEST 1.0.0  ·  by KJH Productions',
                  style: TextStyle(
                    fontFamily: 'Barlow',
                    fontSize: 22,
                    color: Color(0xFFE7AF63),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary =
          shareKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      File('web/social-preview.png').writeAsBytesSync(
        (await image.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List(),
      );
      image.dispose();
    });
  });
}
