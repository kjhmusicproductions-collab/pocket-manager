import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart' show SonicTip;

/// A metal stomp switch with a real bypass-state LED. No decorative animation.
class LedButton extends HookWidget {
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
    final pressed = useState(false);
    final hover = useState(false);
    const led = Palette.effectEnabled;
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
          onShowHoverHighlight: (v) => hover.value = v,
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
            onTapDown: onTap == null ? null : (_) => pressed.value = true,
            onTapUp: onTap == null ? null : (_) => pressed.value = false,
            onTapCancel: () => pressed.value = false,
            child: Opacity(
              opacity: onTap == null ? 0.5 : 1,
              child: SizedBox(
                height: height + (label.isEmpty ? 0 : 20),
                width: 44,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isOn ? led : Palette.effectBypassed,
                        boxShadow: isOn
                            ? [
                                BoxShadow(
                                  color: led.withValues(alpha: 0.55),
                                  blurRadius: 8,
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 100),
                      transform: Matrix4.translationValues(
                        0,
                        (pressed.value || isOn) ? 2.0 : 0,
                        0,
                      ),
                      width: height * 0.50,
                      height: height * 0.50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: hover.value
                              ? Palette.textPrimary
                              : (isOn
                                    ? const Color(0xFFB0B7B4)
                                    : const Color(0xFF626663)),
                          width: isOn ? 1.5 : 1.0,
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isOn
                              ? const [
                                  Color(0xFFD3D5D2),
                                  Color(0xFF8A9091),
                                  Color(0xFFE0E0D8),
                                ]
                              : const [
                                  Color(0xFF888B8A),
                                  Color(0xFF5A5E5F),
                                  Color(0xFF909493),
                                ],
                        ),
                        boxShadow: isOn
                            ? const [
                                BoxShadow(
                                  color: Color(0x99000000),
                                  offset: Offset(0, 0.5),
                                  blurRadius: 1.5,
                                ),
                              ]
                            : const [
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
                            border: Border.all(
                              color: isOn
                                  ? const Color(0xFFEBECE8)
                                  : const Color(0xFF999D9C),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: isOn
                                  ? const [Color(0xFFCFD2CE), Color(0xFF969C9B)]
                                  : const [
                                      Color(0xFF626765),
                                      Color(0xFF777C79),
                                    ],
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
