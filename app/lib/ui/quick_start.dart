import 'package:flutter/widgets.dart';

import '../state/browser_launch.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'browser_launch_button.dart';
import 'sonic_controls.dart';

Future<void> showQuickStart(BuildContext context) => showSonicDialog<void>(
  context: context,
  builder: (context) => SonicDialog(
    maxWidth: 430,
    child: QuickStart(onDismiss: () => Navigator.pop(context)),
  ),
);

class QuickStart extends StatelessWidget {
  const QuickStart({super.key, required this.onDismiss, this.onConnect});

  final VoidCallback onDismiss;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Quick start', style: AppText.dialogTitle),
        const SizedBox(height: 10),
        const Text(
          '1. Connect your pedal over USB or Bluetooth.',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 6),
        const Text(
          '2. Click the preset name to pick a sound.',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 6),
        const Text(
          '3. Tap a switch to turn its effect on or off.',
          style: AppText.uiBody,
        ),
        const SizedBox(height: 8),
        const Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            _EffectKey(Palette.effectEnabled, 'Green · On'),
            _EffectKey(Palette.effectBypassed, 'Dark · Bypass'),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 6,
          children: [
            if (onConnect != null && browserLaunchAction.isNotEmpty)
              const BrowserLaunchButton(inQuickStart: true),
            SonicButton(label: 'Got it', onPressed: onDismiss),
            if (onConnect != null)
              SonicButton(
                label: 'Choose a device',
                isAccent: true,
                onPressed: onConnect,
              ),
          ],
        ),
      ],
    );
  }
}

class _EffectKey extends StatelessWidget {
  const _EffectKey(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: 8),
      ),
      const SizedBox(width: 6),
      Text(label, style: AppText.uiHint),
    ],
  );
}
