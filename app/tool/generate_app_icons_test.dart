import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Export original Pocket Manager SVG to install icons', (
    tester,
  ) async {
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
                child: SvgPicture.asset('assets/images/pocket_manager.svg'),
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
  });
}
