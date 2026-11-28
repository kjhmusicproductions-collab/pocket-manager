import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/ui/preset_browser_page.dart';

import '../support/golden_path.dart';

import '../support/page_harness.dart';

/// Pocket Manager desktop characterization: right-side preset grips, independent
/// branding and manager entry point are intentional changes from SonicMaster.
/// Baseline reviewed on macOS / Flutter 3.44.2, 2026-11-27. Original upstream
/// images remain recoverable in Git history (931a68f4). Do not regenerate an
/// unexplained diff; Linux has separately reviewed raster fixtures; Windows remains unverified.
void main() {
  testWidgets('regular layout, connected', (tester) async {
    await pumpPage(tester, size: const Size(1280, 800));
    await _settleSvgs(tester);

    await expectLater(
      find.byType(PresetBrowserPage),
      matchesGoldenFile(hostGoldenPath('page_regular_1280x800.png')),
    );
  });

  testWidgets('regular layout, disconnected', (tester) async {
    await pumpPage(tester, size: const Size(1280, 800), isConnected: false);
    await _settleSvgs(tester);

    await expectLater(
      find.byType(PresetBrowserPage),
      matchesGoldenFile(
        hostGoldenPath('page_regular_disconnected_1280x800.png'),
      ),
    );
  });
}

/// Settles the page, then checks that every SVG (the logo, the chain icons)
/// has decoded — a decoded picture sits in a FittedBox, an undecoded one is an
/// empty SizedBox — so a golden can never capture blank icons.
Future<void> _settleSvgs(WidgetTester tester) async {
  await tester.pumpAndSettle();

  final svgs = find.byType(SvgPicture);

  expect(svgs, findsWidgets);
  expect(
    find.descendant(of: svgs, matching: find.byType(FittedBox)),
    findsNWidgets(svgs.evaluate().length),
  );
}
