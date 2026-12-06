import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import '../state/external_links.dart';
import '../state/product_info.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'footer_marble_painter.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';

class AppFooter extends HookWidget {
  const AppFooter({super.key, required this.status, required this.tips});
  final String? status;
  final ValueNotifier<String?> tips;
  @override
  Widget build(BuildContext context) {
    final info = useFuture(useMemoized(loadProductInfo));
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Palette.surface,
        border: Border(top: BorderSide(color: Palette.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 46,
            width: double.infinity,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF333638),
                    Color(0xFF222726),
                    Color(0xFF35312E),
                  ],
                ),
              ),
              child: SonicSurface(
                key: const Key('activity-glass'),
                frosted: true,
                radius: 9,
                padding: EdgeInsets.zero,
                child: CustomPaint(
                  key: const Key('activity-marble'),
                  painter: const FooterMarblePainter(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              if (status != null)
                                SonicIconButton(
                                  icon: Icons.info_outline,
                                  label: 'View full operation details',
                                  size: 16,
                                  onPressed: () => showSonicDialog<void>(
                                    context: context,
                                    builder: (_) => _OperationDetails(status!),
                                  ),
                                ),
                              Expanded(
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    status ?? 'Connect a device to start',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.uiHint,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: ValueListenableBuilder<String?>(
                            valueListenable: tips,
                            builder: (_, tip, _) => Align(
                              alignment: Alignment.centerRight,
                              child: tip == null
                                  ? Text(
                                      'Move over a control for tips',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.right,
                                      style: AppText.hoverTip.copyWith(
                                        color: Palette.textMuted,
                                      ),
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      child: Text(
                                        tip,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: AppText.hoverTip.copyWith(
                                          color: Palette.textMuted,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(height: 1, color: Palette.border),
          SizedBox(
            height: 48,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 16,
                  child: Text(
                    'Pocket Manager · TEST ${info.data?.version ?? '1.0.0'}+${info.data?.buildNumber ?? '…'}',
                    style: AppText.uiHint,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FooterAction(
                      label: 'Feedback',
                      onPressed: () => showSonicDialog<void>(
                        context: context,
                        builder: (_) => const _FeedbackDialog(),
                      ),
                    ),
                    Container(width: 1, height: 12, color: Palette.border),
                    const SizedBox(width: 12),
                    if (kIsWeb)
                      _FooterAction(
                        label: '© 2026 KJH Productions',
                        url: 'https://kjhproductions.com/',
                        onPressed: () =>
                            openExternalPage('https://kjhproductions.com/'),
                      )
                    else
                      const Text(
                        '© 2026 KJH Productions',
                        style: AppText.uiHint,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FooterAction extends HookWidget {
  const _FooterAction({required this.label, required this.onPressed, this.url});
  final String label;
  final VoidCallback onPressed;
  final String? url;
  @override
  Widget build(BuildContext context) {
    final focus = useState(false);
    final hover = useState(false);
    return Semantics(
      button: url == null,
      link: url != null,
      linkUrl: url == null ? null : Uri.parse(url!),
      label: label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => focus.value = v,
        onShowHoverHighlight: (v) => hover.value = v,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(horizontal: url == null ? 12 : 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: focus.value ? Palette.accent : const Color(0x00000000),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppText.uiHint.copyWith(
                    color: hover.value
                        ? Palette.textPrimary
                        : Palette.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OperationDetails extends StatelessWidget {
  const _OperationDetails(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => SonicDialog(
    maxWidth: 680,
    frosted: true,
    isScrollable: false,
    child: SizedBox(
      height: math.min(340, MediaQuery.sizeOf(context).height - 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Operation details', style: AppText.uiTitle),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              child: Text(message, style: AppText.uiBody),
            ),
          ),
          const SizedBox(height: 12),
          SonicButton(label: 'Close', onPressed: () => Navigator.pop(context)),
        ],
      ),
    ),
  );
}

class _FeedbackDialog extends HookWidget {
  const _FeedbackDialog();
  @override
  Widget build(BuildContext context) {
    final text = useTextEditingController();
    final copied = useState(false);
    return SonicDialog(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Feedback', style: AppText.uiTitle),
          const SizedBox(height: 8),
          const Text(
            'Write a short report, then copy it to share with KJH Productions. Only what you type is included; no presets or device logs are attached.',
            style: AppText.uiBody,
          ),
          const SizedBox(height: 12),
          SonicField(controller: text, hintText: 'What happened?'),
          const SizedBox(height: 12),
          SonicButton(
            label: copied.value ? 'Copied' : 'Copy feedback',
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: 'Pocket Manager · TEST 1.0.0\n${text.text}',
                ),
              );
              copied.value = true;
            },
          ),
          const SizedBox(height: 8),
          SonicButton(label: 'Close', onPressed: () => Navigator.pop(context)),
        ],
      ),
    );
  }
}
