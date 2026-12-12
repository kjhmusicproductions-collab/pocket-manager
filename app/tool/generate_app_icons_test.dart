import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Export Pocket Manager website artwork', (tester) async {
    await (FontLoader(
      'Barlow',
    )..addFont(rootBundle.load('assets/fonts/Barlow-Regular.ttf'))).load();
    await (FontLoader(
      'Barlow Semibold',
    )..addFont(rootBundle.load('assets/fonts/Barlow-SemiBold.ttf'))).load();

    final dark = await rootBundle.loadString(
      'assets/images/pocket_manager_mark.svg',
    );
    final light = dark
        .replaceAll('#33302A', '#F1EBDF')
        .replaceAll('#24221D', '#E5DCCB')
        .replaceAll('#F1EADB', '#29271F');
    // Let iOS and maskable launchers apply their own rounding. Inset the
    // glyph so the preset list stays inside the maskable icon safe circle.
    final fullBleed = dark
        .replaceFirst(' rx="108"', '')
        .replaceFirst(
          'translate(52 52) scale(17)',
          'translate(91 91) scale(13.75)',
        );

    for (final (size, svg, path) in [
      (64.0, dark, 'web/favicon.png'),
      (64.0, light, 'web/favicon-light.png'),
      (180.0, fullBleed, 'web/icons/apple-touch-icon.png'),
      for (final size in [192, 512]) ...[
        (size.toDouble(), dark, 'web/icons/Icon-$size.png'),
        (size.toDouble(), fullBleed, 'web/icons/Icon-maskable-$size.png'),
      ],
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: size,
                child: SvgPicture.string(svg),
              ),
            ),
          ),
        ),
      );
      await exportPng(tester, key, path);
    }

    tester.view.physicalSize = const Size(1200, 630);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: Container(
            color: const Color(0xFF181713),
            padding: const EdgeInsets.symmetric(horizontal: 96),
            child: Row(
              children: [
                SizedBox.square(dimension: 320, child: SvgPicture.string(dark)),
                const SizedBox(width: 72),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Pocket Manager',
                        style: TextStyle(
                          fontFamily: 'Barlow Semibold',
                          fontSize: 76,
                          color: Color(0xFFF1EADB),
                        ),
                      ),
                      SizedBox(height: 14),
                      Text(
                        'V1.0.0 by KJH Productions',
                        style: TextStyle(
                          fontFamily: 'Barlow',
                          fontSize: 32,
                          color: Color(0xFFCFC5B4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await exportPng(tester, key, 'web/social-preview.png');
  });
}

Future<void> exportPng(WidgetTester tester, GlobalKey key, String path) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
      File(path).writeAsBytesSync(bytes);
    } finally {
      image.dispose();
    }
  });
}
