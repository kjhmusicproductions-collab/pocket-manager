import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonicmaster/device/device_model.dart';
import 'package:sonicmaster/device/firmware_profile.dart';
import 'package:sonicmaster/model/cfw_display_catalog.dart';
import 'package:sonicmaster/state/data_providers.dart';
import 'package:sonicmaster/state/device_providers.dart';
import 'package:sonicmaster/state/names_providers.dart';
import 'package:sonicmaster/state/preset_providers.dart';
import 'package:sonicmaster/theme/app_colors.dart';
import 'package:sonicmaster/ui/chain_view.dart';
import 'package:sonicmaster/ui/knob_control.dart';
import 'package:sonicmaster/ui/module_editor.dart';
import 'package:sonicmaster/ui/sonic_controls.dart';

import '../support/sonic_host.dart';
import '../support/test_assets.dart';

void main() {
  for (final size in [const Size(1280, 800), const Size(568, 320)]) {
    for (final module in [
      (id: 4, effect: 416, label: 'Entirely Custom Speaker Cabinet'),
      (id: 9, effect: 901, label: 'Entirely Custom Amplifier Clone'),
    ]) {
      testWidgets(
        'effect slot sources are identified at $size for ${module.id}',
        (tester) async {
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
              effectiveDeviceModelProvider.overrideWith(
                (_) => DeviceModel.pocketMaster,
              ),
              connectionStateProvider.overrideWith((_) => true),
              cfw115SessionProvider.overrideWith((_) => true),
              currentSelectedEffectsProvider.overrideWith(
                (_) => {module.id: module.effect},
              ),
              userNamesProvider.overrideWith(
                (_) => {module.effect: module.label},
              ),
            ],
            home: SingleChildScrollView(child: ModuleEditor(module.id)),
          );
          await tester.pumpAndSettle();
          final picker = find.byType(SonicDropdown<int>);
          await tester.tap(picker);
          await tester.pumpAndSettle();

          final source = module.id == 4 ? 'User IR' : 'User Clone';
          expect(find.text(source), findsNWidgets(5));
          expect(find.text('$source · CFW'), findsNWidgets(5));
          expect(
            find.text('CFW'),
            module.id == 4 ? findsOneWidget : findsNothing,
          );
          final badge = tester.widget<Text>(find.text('$source · CFW').first);
          final parts = (badge.textSpan! as TextSpan).children!
              .cast<TextSpan>();
          final tint = module.id == 4 ? Palette.ir : Palette.clone;
          expect(tester.widget<SonicDropdown<int>>(picker).tint, tint);
          expect(parts.first.style!.color, tint);
          expect(parts.last.style!.color, Palette.cfw);
          if (module.id == 4) {
            expect(find.text('Bass 4x10'), findsOneWidget);
            expect(find.text('Mark 2x10'), findsNothing);
            expect(find.text('Ampg 4x10'), findsNothing);
          }
          expect(find.text('Stock'), findsNothing);
          await tester.ensureVisible(find.text('$source · CFW').first);
          await tester.pumpAndSettle();
          expect(
            find.text('$source · CFW').first.hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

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
      expect(find.byType(KnobControl), findsWidgets);
      expect(
        tester.widgetList<KnobControl>(find.byType(KnobControl)),
        everyElement(
          isA<KnobControl>().having((knob) => knob.isEnabled, 'enabled', false),
        ),
      );
      expect(find.textContaining('Check or confirm CFW 1.1.5'), findsOneWidget);
    });
  }
}
