import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart' show SonicTip;

/// A metal stomp switch with a real bypass-state LED. No decorative animation.
class LedButton extends StatelessWidget {
  const LedButton({
    super.key,
    required this.isOn,
    required this.label,
    this.onTap,
    this.height = 40,
  });
  final bool isOn;
  final String label;
  final VoidCallback? onTap;
  final double height;
  @override
  Widget build(BuildContext context) {
    return SonicTip(
      message: isOn
          ? 'Effect enabled · click to bypass'
          : 'Effect bypassed · click to enable',
      child: Semantics(
        button: true,
        toggled: isOn,
        enabled: onTap != null,
        label: label.isEmpty ? 'Effect bypass' : label,
        child: FocusableActionDetector(
          enabled: onTap != null,
          mouseCursor: onTap == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onTap?.call();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Opacity(
              opacity: onTap == null ? 0.5 : 1,
              child: SizedBox(
                height: height + (label.isEmpty ? 0 : 20),
                width: 44,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isOn ? Palette.accent : const Color(0xFF5D5B57),
                        boxShadow: isOn
                            ? [
                                BoxShadow(
                                  color: Palette.accent.withValues(alpha: 0.3),
                                  blurRadius: 6,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: height * 0.56,
                      height: height * 0.56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF777B7C)),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFFD3D5D2),
                            Color(0xFF8A9091),
                            Color(0xFFE0E0D8),
                          ],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x77000000),
                            offset: Offset(0, 2),
                            blurRadius: 3,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Container(
                          width: height * 0.36,
                          height: height * 0.36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFEBECE8)),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFCFD2CE), Color(0xFF969C9B)],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (label.isNotEmpty) Text(label, style: AppText.uiHint),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
