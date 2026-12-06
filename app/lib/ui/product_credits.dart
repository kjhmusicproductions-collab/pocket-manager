import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import '../state/product_info.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

class ProductCredits extends HookWidget {
  const ProductCredits({super.key});
  @override
  Widget build(BuildContext context) {
    final info = useFuture(useMemoized(loadProductInfo));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('About Pocket Manager', style: AppText.uiLabel),
        const SizedBox(height: 8),
        Text(
          'TEST ${info.data?.version ?? '1.0.0'} · build ${info.data?.buildNumber ?? '…'} · KJH Productions',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 12),
        const Text(
          'SonicMaster © 2026 Andrii Klaptsov (Skyggedans), MIT. Workflow reference: PocketEdit by suckyble.',
          style: AppText.uiHint,
        ),
        const SizedBox(height: 12),
        const Text(
          'Barlow and Roboto Mono: SIL OFL. Material icons and folder symbol: Apache 2.0. Independent KJH Productions test build.',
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
      ],
    );
  }
}
