import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

class ProductCredits extends HookWidget {
  const ProductCredits({super.key});
  @override
  Widget build(BuildContext context) {
    final info = useFuture(useMemoized(PackageInfo.fromPlatform));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('About Pocket Manager', style: AppText.uiLabel),
        const SizedBox(height: 8),
        Text(
          'TEST ${info.data?.version ?? '1.0.0'} · build ${info.data?.buildNumber ?? '2'} · KJH Productions',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 12),
        const Text(
          'Based on SonicMaster. Copyright © 2026 Andrii Klaptsov (Skyggedans), MIT License. Original license and notices remain included. PocketEdit by suckyble informed workflow research; its unlicensed code and graphics are not bundled.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 12),
        const Text(
          'Barlow and Roboto Mono: SIL OFL. Material icons and folder identity: Apache 2.0. KJH additions include guarded preset management, recovery, app-connected ranges, Master lock and the interface. Independent test build; not an official SONICAKE application.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SonicButton(
              label: 'SonicMaster source',
              onPressed: () => Clipboard.setData(
                const ClipboardData(
                  text: 'https://github.com/Skyggedans/SonicMaster',
                ),
              ),
            ),
            SonicButton(
              label: 'PocketEdit reference',
              onPressed: () => Clipboard.setData(
                const ClipboardData(
                  text: 'https://github.com/suckyble/PocketEdit',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Pocket Control configuration and standalone range looping are not verified. Smart Gain is coming soon. Hardware audio readback is unavailable; backup originals must be supplied.',
          style: AppText.uiHint,
        ),
      ],
    );
  }
}
