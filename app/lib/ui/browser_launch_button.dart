import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../state/browser_launch.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

/// Web-only launch and installation help. Installed windows hide this entry.
class BrowserLaunchButton extends StatefulWidget {
  const BrowserLaunchButton({
    super.key,
    this.inSettings = false,
    this.inlineHelp = false,
    this.inQuickStart = false,
  });

  final bool inSettings;
  final bool inlineHelp;
  final bool inQuickStart;

  @override
  State<BrowserLaunchButton> createState() => _BrowserLaunchButtonState();
}

class _BrowserLaunchButtonState extends State<BrowserLaunchButton> {
  bool _showInstructions = false;

  @override
  Widget build(BuildContext context) {
    final action = browserLaunchAction;
    if (action.isEmpty) return const SizedBox.shrink();
    final recommendChrome = action == 'chrome' || action == 'iosChrome';
    final appleMobile = action == 'iosChrome' || action == 'iosInstall';
    final instructions = recommendChrome
        ? '${appleMobile ? 'Use Chrome on a computer to connect a pedal.' : 'Use Chrome to connect over USB or Bluetooth.'} '
              'If Chrome doesn’t open, copy the link and paste it into Chrome.'
        : appleMobile
        ? 'In Chrome, tap Share → Add to Home Screen.'
        : 'If Chrome can’t start installation here, open ⋮ → Cast, save, and share → Install page as app.';

    return Padding(
      padding: EdgeInsets.only(top: widget.inQuickStart ? 0 : 12),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: widget.inSettings ? .start : .center,
        children: [
          if (recommendChrome &&
              !widget.inSettings &&
              !widget.inQuickStart) ...[
            Text(
              appleMobile
                  ? 'For pedal connections, use Chrome on a computer.'
                  : 'Use Chrome to connect over USB or Bluetooth.',
              style: AppText.uiHint,
              textAlign: .center,
            ),
            const SizedBox(height: 8),
          ],
          SonicButton(
            label: recommendChrome ? 'Open in Chrome' : 'Install App',
            onPressed: () async {
              if (recommendChrome) openInChrome();
              if (action == 'install') {
                final result = await requestAppInstallation();
                if (!mounted) return;
                if (result == 'accepted') setState(() {});
                if (result != 'unavailable') return;
              }
              if (widget.inlineHelp) {
                setState(() => _showInstructions = true);
                return;
              }
              if (!context.mounted) return;
              await showSonicDialog<void>(
                context: context,
                builder: (_) => _BrowserLaunchDialog(
                  recommendChrome: recommendChrome,
                  instructions: instructions,
                ),
              );
            },
          ),
          if (_showInstructions) ...[
            const SizedBox(height: 12),
            Text(instructions, style: AppText.dialogBody, textAlign: .center),
            if (recommendChrome) ...[
              const SizedBox(height: 8),
              const _CopyLinkButton(),
            ],
          ],
        ],
      ),
    );
  }
}

class _BrowserLaunchDialog extends StatelessWidget {
  const _BrowserLaunchDialog({
    required this.recommendChrome,
    required this.instructions,
  });

  final bool recommendChrome;
  final String instructions;

  @override
  Widget build(BuildContext context) {
    final chrome = recommendChrome;
    return SonicDialog(
      maxWidth: 410,
      frosted: true,
      isScrollable: false,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Text(
                    chrome ? 'Open in Google Chrome' : 'Install Pocket Manager',
                    style: AppText.dialogTitle,
                  ),
                  const SizedBox(height: 10),
                  Text(instructions, style: AppText.dialogBody),
                  if (chrome) ...[
                    const SizedBox(height: 10),
                    Text(browserLaunchUrl, style: AppText.uiHint),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: .end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (chrome) const _CopyLinkButton(),
              SonicButton(
                label: 'Close',
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CopyLinkButton extends StatefulWidget {
  const _CopyLinkButton();

  @override
  State<_CopyLinkButton> createState() => _CopyLinkButtonState();
}

class _CopyLinkButtonState extends State<_CopyLinkButton> {
  String _label = 'Copy link';

  @override
  Widget build(BuildContext context) => SonicButton(
    label: _label,
    onPressed: () async {
      try {
        await Clipboard.setData(ClipboardData(text: browserLaunchUrl));
        if (mounted) setState(() => _label = 'Copied');
      } catch (_) {
        if (mounted) setState(() => _label = 'Copy failed');
      }
    },
  );
}
