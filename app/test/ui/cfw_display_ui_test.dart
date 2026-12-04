import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/model/cfw_display_catalog.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/ui/chain_view.dart';
import 'package:sonicmaster/ui/knob_control.dart';
import 'package:sonicmaster/ui/module_editor.dart';

import '../support/sonic_host.dart';
import '../support/test_assets.dart';

void main() {
  for (final size in [const Size(1280, 800), const Size(568, 320)]) {
    testWidgets('CFW effect card and read-only editor fit at $size', (
      tester,
    ) async {
      await pumpSonicHost(
        tester,
        size: size,
        overrides: [
          dataAssetsProvider.overrideWith(
            (_) => withCfwDisplayCatalog(loadTestDataAssets()),
          ),
          firmwareProfileProvider.overrideWith(
            (_) => FirmwareProfile.pocketMasterCfw,
          ),
          currentSelectedEffectsProvider.overrideWith((_) => {7: 717}),
        ],
        home: const SingleChildScrollView(
          child: Column(
            children: [
              ModuleCard(
                iconId: 7,
                name: 'DLY',
                effect: 'Float',
                isOn: true,
                isSelected: true,
                isEnabled: false,
                isCfwModel: true,
              ),
              ModuleEditor(7),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('DLY · CFW'), findsOneWidget);
      expect(find.text('Float'), findsWidgets);
      expect(find.byType(KnobControl), findsNothing);
      expect(
        find.textContaining('Parameter readback is not verified'),
        findsOneWidget,
      );
    });
  }
}
