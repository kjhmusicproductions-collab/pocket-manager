import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/material.dart'; // Icons glyph font only
import 'package:flutter_hooks/flutter_hooks.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'hover_tips.dart';
import 'sonic_metrics.dart';

/// Official UI-kit controls, faithful to `UI Kit (standalone).html`:
/// [SonicToggle] reproduces the BOOST toggle and [SonicDropdown] the MODE
/// dropdown. All boolean toggles and dropdowns in the app use these.

/// The BOOST toggle: a recessed dark track with an orange fill that fades in
/// when on and a knob that slides across. [onChanged] null → disabled/dimmed.
class SonicToggle extends StatelessWidget {
  const SonicToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.height = 26,
    this.effectBypass = false,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final double height;
  final bool effectBypass;

  @override
  Widget build(BuildContext context) {
    // Proportions taken verbatim from the kit (track 104×46, knob 36, margin 5,
    // travel 58) and scaled by [height].
    final h = height;
    final s = h / 46; // scale vs the kit's native 46px track
    final w = h * 104 / 46;
    final m = h * 5 / 46;
    final knob = h - 2 * m;
    final travel = w - knob - 2 * m;
    final isEnabled = onChanged != null;

    return MouseRegion(
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Opacity(
        opacity: isEnabled ? 1 : 0.4,
        child: GestureDetector(
          behavior: .opaque,
          onTap: isEnabled ? () => onChanged!(!value) : null,
          child: Semantics(
            toggled: value,
            enabled: isEnabled,
            label: effectBypass ? 'Effect enabled' : null,
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(
                children: [
                  // recessed track
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(h / 2),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF14100C), Color(0xFF211C18)],
                      ),
                    ),
                  ),
                  // fake the inset top shadow (Flutter has no inset box-shadow)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(h / 2),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x8C000000), Color(0x00000000)],
                            stops: [0.0, 0.35],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // orange fill — fades in when on
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(m * 0.85),
                      child: AnimatedOpacity(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        opacity: value ? 1 : 0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(h / 2),
                            // Vertical linear gradient (dark top -> light bottom),
                            // mirroring the off-state track's black gradient
                            // direction (#14100C -> #211C18) — reads cleaner than
                            // the old radial hotspot.
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: effectBypass
                                  ? const [
                                      Color(0xFF3B5A15),
                                      Color(0xFF7CA82D),
                                      Palette.effectEnabled,
                                    ]
                                  : const [
                                      Color(0xFF9C4A08),
                                      Color(0xFFD5720F),
                                      Color(0xFFF4972A),
                                    ],
                              stops: [0.0, 0.5, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // sliding knob
                  AnimatedPositioned(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    curve: const Cubic(0.4, 0.15, 0.3, 1),
                    top: m,
                    left: value ? m + travel : m,
                    width: knob,
                    height: knob,
                    child: Opacity(
                      opacity: effectBypass && !value ? 0.54 : 1,
                      child: CustomPaint(
                        size: Size(knob, knob),
                        painter: _ToggleKnobPainter(s),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the toggle knob as a convex disc, reproducing the kit's knob shadows
/// (which are inset — Flutter has no inset box-shadow, so they're drawn as
/// blurred crescents clipped inside the circle):
///   box-shadow: inset 0 1px 2px rgba(255,255,255,.14),  // top highlight rim
///               inset 0 -3px 6px rgba(0,0,0,.8),          // bottom shadow
///               0 3px 6px rgba(0,0,0,.55);                // drop shadow
/// [s] scales the kit's native px values (46px track) to the rendered size.
class _ToggleKnobPainter extends CustomPainter {
  const _ToggleKnobPainter(this.s);

  final double s;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    final circle = Rect.fromCircle(center: c, radius: r);
    // Oversized rect so the inset-shadow crescents' outer edge is far away.
    final big = Rect.fromLTRB(
      -size.width,
      -size.height,
      size.width * 2,
      size.height * 2,
    );

    // outer drop shadow: 0 3px 6px rgba(0,0,0,.55)
    canvas.drawCircle(
      c + Offset(0, 3 * s),
      r,
      Paint()
        ..color = const Color(0x8C000000)
        ..maskFilter = MaskFilter.blur(.normal, 3 * s),
    );

    // body: linear gradient #322C27 (top) -> #17130F (bottom)
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF322C27), Color(0xFF17130F)],
        ).createShader(circle),
    );

    // inset shadows live inside the disc.
    canvas.save();
    canvas.clipPath(Path()..addOval(circle));

    // inset bottom shadow (inset 0 -3px 6px rgba(0,0,0,.8)): dark crescent along
    // the bottom inner edge — the shadow shows where the up-shifted disc isn't.
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(big),
        Path()..addOval(circle.translate(0, -3 * s)),
      ),
      Paint()
        ..color = const Color(0xCC000000)
        ..maskFilter = MaskFilter.blur(.normal, 3 * s),
    );

    // inset top highlight (inset 0 1px 2px rgba(255,255,255,.14)): bright rim
    // along the top inner edge (down-shifted disc leaves the top crescent).
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(big),
        Path()..addOval(circle.translate(0, 1 * s)),
      ),
      Paint()
        ..color = const Color(0x24FFFFFF)
        ..maskFilter = MaskFilter.blur(.normal, 1 * s),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_ToggleKnobPainter oldDelegate) => oldDelegate.s != s;
}

/// A recessed (concave) black well, matching the inactive [SonicToggle] body:
/// the same black vertical gradient plus inset shadows. Flutter has no inset
/// box-shadow, so the shadows are painted as blurred regions clipped inside the
/// rounded rect. [accent] optionally paints a rounded bar down the left edge.
class SonicRecess extends StatelessWidget {
  const SonicRecess({
    super.key,
    required this.child,
    this.radius = 10,
    this.padding = EdgeInsets.zero,
    this.accent,
    this.colors,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? accent;

  /// Optional top→bottom fill gradient; defaults to the black toggle-track
  /// gradient. Pass a grey pair to sink a well into a lighter surround.
  final List<Color>? colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors?.last ?? Palette.background,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: accent ?? Palette.border),
      ),
      child: child,
    );
  }
}

/// The kit's PUSH button: a raised (convex) plate that presses into a recessed
/// (concave) well with an orange label while held — the same relief vocabulary
/// as the toggle knob (raised) and body (recessed). [accent] keeps the label
/// orange at rest too, for a primary/destructive action. [onPressed] null →
/// disabled/dimmed.
class SonicButton extends HookWidget {
  const SonicButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 44,
    this.minWidth = 104,
    this.isAccent = false,
    this.maxLabelLines,
    this.tint,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final double minWidth;
  final bool isAccent;
  final int? maxLabelLines;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final isDown = useState(false);
    final hovered = useState(false);
    final focused = useState(false);
    final enabled = onPressed != null;
    final accent = tint ?? Palette.accent;
    final fill = isAccent ? accent : Palette.surfaceMuted;
    return Semantics(
      button: true,
      enabled: enabled,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowHoverHighlight: (v) => hovered.value = v,
        onShowFocusHighlight: (v) => focused.value = v,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed?.call();
              return null;
            },
          ),
        },
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => isDown.value = true : null,
          onTapUp: enabled
              ? (_) {
                  isDown.value = false;
                  onPressed!();
                }
              : null,
          onTapCancel: () => isDown.value = false,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Container(
              constraints: BoxConstraints(
                minWidth: minWidth,
                minHeight: height,
                maxHeight: height,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: isDown.value
                    ? Color.lerp(fill, Palette.background, 0.2)
                    : hovered.value
                    ? Color.lerp(fill, Palette.textPrimary, 0.07)
                    : fill,
                boxShadow: focused.value
                    ? [BoxShadow(color: Palette.textPrimary, spreadRadius: 2)]
                    : null,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: focused.value || isAccent
                      ? accent
                      : tint?.withValues(alpha: 0.35) ?? Palette.border,
                ),
              ),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: maxLabelLines,
                  overflow: maxLabelLines == null
                      ? null
                      : TextOverflow.ellipsis,
                  textAlign: maxLabelLines == null ? null : TextAlign.center,
                  style: AppText.button.copyWith(
                    fontSize: height < 32 ? 12 : 14,
                    color: isAccent
                        ? Palette.background
                        : tint ?? Palette.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A non-knob control (toggle / dropdown / button / readout) laid out to match
/// [KnobControl]'s cell so panels line up: an empty top row the height of the
/// knob's value readout, then a body region the height of the knob with
/// [control] centered (its center on the knob's center), then [label] in the
/// knob's label style. Used by the module editor and the DLY tap-tempo row.
class PanelCell extends StatelessWidget {
  const PanelCell({
    super.key,
    required this.control,
    this.label = '',
    this.labelColor,
  });

  final Widget control;
  final String label;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final metrics = SonicMetrics.of(context);

    return Padding(
      padding: EdgeInsets.all(metrics.knobCellPadding),
      child: Column(
        mainAxisSize: .min,
        children: [
          Text(' ', style: metrics.knobValueStyle), // reserve readout height
          // A Column that fills the knob-body height and centers its single
          // child puts the control's center on the knob's center — while
          // shrink-wrapping width (a bare Center would expand to panel width).
          SizedBox(
            height: metrics.panelKnobSize + 4,
            child: Column(mainAxisAlignment: .center, children: [control]),
          ),
          Text(
            label.toUpperCase(),
            style: metrics.knobLabelStyle.copyWith(color: labelColor),
          ),
        ],
      ),
    );
  }
}

/// The shared pop-up shell: a [SonicSurface] plate, centred. All dialogs use
/// this so pop-ups share one look.
///
/// Phone heights: [child] scrolls inside the plate when the screen leaves too
/// little height for it ([isScrollable]); content that fits lays out exactly
/// as a plain padded plate, and its scroll view stays inert. In compact the
/// plate also sits in the space above the soft keyboard. Dialogs that pin
/// their own header or actions around a Flexible region pass
/// `isScrollable: false` and get a bounded height instead.
class SonicDialog extends StatelessWidget {
  const SonicDialog({
    super.key,
    required this.child,
    this.maxWidth = 460,
    this.padding,
    this.isScrollable = true,
    this.frosted = false,
  });

  final Widget child;
  final double maxWidth;

  /// Inner padding; null takes the layout's [SonicMetrics.dialogPadding].
  final EdgeInsetsGeometry? padding;

  /// Whether [child] scrolls when the plate is shorter than it.
  final bool isScrollable;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final metrics = SonicMetrics.of(context);
    final inner = padding ?? metrics.dialogPadding;
    // Compact: lift the plate above the soft keyboard. A plain (not
    // animated) inset: EditableText reveals its caret one frame after the
    // keyboard metrics change and must see the final layout. Regular never
    // moves (and takes no viewInsets dependency): desktop has no soft
    // keyboard, and tablets keep today's behaviour.
    final keyboardInset = metrics.isCompact
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Center(
        child: Padding(
          padding: metrics.dialogMargin,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SonicSurface(
              radius: 16,
              frosted: frosted,
              padding: EdgeInsets.zero,
              child: isScrollable
                  // Clamping on every platform: no bounce, and the scroll
                  // view stays inert while the content fits.
                  ? SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      padding: inner,
                      child: child,
                    )
                  : Padding(padding: inner, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Presents [builder] as a modal over a dimmed barrier — the Material-free
/// replacement for `showDialog`. Uses `showGeneralDialog` (from the widgets
/// layer), so it needs no `Material` ancestor or `MaterialLocalizations`.
Future<T?> showSonicDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Duration? transitionDuration,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'dismiss',
    barrierColor: Palette.scrim,
    transitionDuration: MediaQuery.maybeOf(context)?.disableAnimations == true
        ? Duration.zero
        : transitionDuration ?? const Duration(milliseconds: 160),
    pageBuilder: (context, _, _) => builder(context),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// One entry in a [SonicDropdown] / [SonicSegmented].
typedef SonicItem<T> = ({T value, String label});

/// The EQ segmented control: a rounded bar of equal segments. The active
/// segment reads pressed/sunken (dark gradient, orange text); inactive segments
/// read raised (lighter gradient, light text). [onChanged] null → disabled.
/// [width] fixes the bar width (segments split it equally); null → segments
/// size to their labels.
class SonicSegmented<T> extends StatelessWidget {
  const SonicSegmented({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.height = 34,
    this.width,
    this.isExpanded = false,
    this.disabledValues = const {},
    this.segmentPadding = 16,
    this.isFlat = false,
  });

  final T value;
  final List<SonicItem<T>> segments;
  final ValueChanged<T>? onChanged;
  final double height;
  final double? width;

  /// Fill the available width (segments split it equally). [width] implies this.
  final bool isExpanded;

  /// Segment values that are individually greyed out and non-tappable while the
  /// bar as a whole stays enabled (e.g. an already-claimed footswitch).
  final Set<T> disabledValues;

  /// Horizontal padding inside each segment, around its label.
  final double segmentPadding;
  final bool isFlat;

  @override
  Widget build(BuildContext context) {
    final isEnabled = onChanged != null;
    final isFilled = width != null || isExpanded;
    final segmentWidgets = [
      for (final (i, seg) in segments.indexed)
        _Segment(
          label: seg.label,
          isFlat: isFlat,
          isActive: seg.value == value,
          hasDivider: i > 0,
          isEnabled: isEnabled && !disabledValues.contains(seg.value),
          isDimmed: isEnabled && disabledValues.contains(seg.value),
          padding: segmentPadding,
          onTap: isEnabled && !disabledValues.contains(seg.value)
              ? () => onChanged!(seg.value)
              : null,
        ),
    ];

    final children = isFilled
        ? [for (final s in segmentWidgets) Expanded(child: s)]
        : segmentWidgets;

    Widget bar = ClipRRect(
      borderRadius: BorderRadius.circular(isFlat ? 8 : 11),
      child: Row(mainAxisSize: isFilled ? .max : .min, children: children),
    );

    if (width != null) bar = SizedBox(width: width, child: bar);

    return Opacity(
      opacity: isEnabled ? 1 : 0.45,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(isFlat ? 8 : 11),
          boxShadow: isFlat
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x80000000),
                    offset: Offset(0, 3),
                    blurRadius: 6,
                  ),
                ],
        ),
        child: bar,
      ),
    );
  }
}

/// One segment of a [SonicSegmented] bar. Active reads pressed/sunken (dark
/// gradient, orange text); inactive reads raised (lighter gradient, light text).
class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.isFlat,
    required this.isActive,
    required this.hasDivider,
    required this.isEnabled,
    required this.isDimmed,
    required this.padding,
    required this.onTap,
  });

  final String label;
  final bool isFlat;
  final bool isActive;
  final bool hasDivider;
  final bool isEnabled;
  final bool isDimmed;
  final double padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: Container(
          height: double.infinity,
          padding: EdgeInsets.symmetric(horizontal: padding),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isFlat
                ? (isActive ? Palette.textPrimary : Palette.surface)
                : null,
            gradient: isFlat
                ? null
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: isActive
                        ? const [Color(0xFF14100C), Color(0xFF201B17)]
                        : const [Color(0xFF2A2521), Color(0xFF17130F)],
                  ),
            border: hasDivider
                ? const Border(
                    left: BorderSide(color: Color(0x8C000000), width: 1),
                  )
                : null,
          ),
          // scaleDown shrinks a label that would otherwise overflow its (equal)
          // segment slice — e.g. "Pocket Master" against "Auto"/"Smart Box" —
          // instead of clipping it. Labels that already fit are left untouched.
          child: FittedBox(
            fit: .scaleDown,
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              style: AppText.segmentLabel.copyWith(
                color: isFlat
                    ? (isActive ? Palette.background : Palette.textMuted)
                    : isDimmed
                    ? Palette.textDim
                    : isActive
                    ? Palette.accent
                    : Palette.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The MODE dropdown: a raised pill that opens a gradient menu of options with
/// a selected-highlight. [width] fixes the trigger + menu width; when null the
/// trigger sizes to content and the menu matches its measured width.
class SonicDropdown<T> extends HookWidget {
  const SonicDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.width,
    this.markerFor,
    this.tint,
    this.isEnabled = true,
    this.height = 40,
  });

  final T? value;
  final List<SonicItem<T>> items;
  final ValueChanged<T> onChanged;
  final String? Function(T)? markerFor;
  final Color? tint;
  final double? width;
  final bool isEnabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    final controller = useMemoized(() => OverlayPortalController(), const []);
    final link = useMemoized(() => LayerLink(), const []);
    final triggerKey = useMemoized(() => GlobalKey(), const []);
    final isOpen = useState(false);

    final label = items.isEmpty
        ? ''
        : items
              .firstWhere((it) => it.value == value, orElse: () => items.first)
              .label;

    void close() {
      controller.hide();
      isOpen.value = false;
    }

    void toggle() {
      if (!isEnabled) return;

      if (controller.isShowing) {
        controller.hide();
      } else {
        controller.show();
      }

      isOpen.value = controller.isShowing;
    }

    return CompositedTransformTarget(
      link: link,
      child: OverlayPortal(
        controller: controller,
        overlayChildBuilder: (context) => _DropdownMenu<T>(
          link: link,
          triggerKey: triggerKey,
          items: items,
          value: value,
          width: width,
          markerFor: markerFor,
          tint: tint,
          onSelected: (v) {
            onChanged(v);
            close();
          },
          onDismiss: close,
        ),
        child: _DropdownTrigger(
          triggerKey: triggerKey,
          label: label,
          tint: tint,
          isOpen: isOpen.value,
          width: width,
          isEnabled: isEnabled,
          height: height,
          onTap: toggle,
        ),
      ),
    );
  }
}

class _DropdownTrigger extends StatelessWidget {
  const _DropdownTrigger({
    required this.triggerKey,
    required this.label,
    required this.tint,
    required this.isOpen,
    required this.width,
    required this.isEnabled,
    required this.height,
    required this.onTap,
  });

  final GlobalKey triggerKey;
  final String label;
  final Color? tint;
  final bool isOpen;
  final double? width;
  final bool isEnabled;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Widget trigger = Container(
      key: triggerKey,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2C2621), Color(0xFF17130F)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x80000000),
            offset: Offset(0, 3),
            blurRadius: 6,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: width == null ? .min : .max,
        mainAxisAlignment: .spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: .ellipsis,
              style: AppText.controlLabel.copyWith(
                color: tint ?? Palette.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AnimatedRotation(
            turns: isOpen ? 0.5 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: Icon(
              Icons.keyboard_arrow_down,
              size: 22,
              color: tint ?? Palette.accent,
            ),
          ),
        ],
      ),
    );

    if (width != null) {
      trigger = SizedBox(width: width, child: trigger);
    }

    return MouseRegion(
      cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: Opacity(
        opacity: isEnabled ? 1 : 0.45,
        child: GestureDetector(onTap: onTap, child: trigger),
      ),
    );
  }
}

/// Gap between a [SonicDropdown] trigger and its menu.
const double _menuGap = 6;

/// Closest a menu may come to a screen edge or the soft keyboard.
const double _menuMargin = 8;

/// Tallest a menu's list grows before it scrolls.
const double _menuMaxHeight = 300;

/// The menu plate's vertical chrome: [SonicSurface] padding 6 plus a 1-px
/// border, top and bottom.
const double _menuChrome = 14;

/// Where a [SonicDropdown] menu opens: above or below its trigger, how tall its
/// list may grow, and how far it shifts sideways to stay on screen.
typedef DropdownPlacement = ({bool isAbove, double maxHeight, double dx});

/// Places a dropdown menu for a [trigger] (global rect) on a [screen] whose
/// bottom [bottomInset] px the soft keyboard covers. It opens below unless the
/// list doesn't fit there and there is more room above; `maxHeight` caps the
/// list to the chosen side's room and the usual 300 px; `dx` shifts the menu
/// back on screen horizontally. A menu that fits below is placed as before.
DropdownPlacement placeDropdownMenu({
  required Rect trigger,
  required Size screen,
  required double bottomInset,
  required double menuWidth,
  required double contentHeight,
}) {
  final wanted = math.min(contentHeight, _menuMaxHeight) + _menuChrome;
  final spaceBelow =
      screen.height - bottomInset - _menuMargin - _menuGap - trigger.bottom;
  final spaceAbove = trigger.top - _menuGap - _menuMargin;
  final isAbove = spaceBelow < wanted && spaceAbove > spaceBelow;
  final room = isAbove ? spaceAbove : spaceBelow;
  final maxLeft = math.max(_menuMargin, screen.width - _menuMargin - menuWidth);

  return (
    isAbove: isAbove,
    maxHeight: clampDouble(room - _menuChrome, 0, _menuMaxHeight),
    dx: clampDouble(trigger.left, _menuMargin, maxLeft) - trigger.left,
  );
}

class _DropdownMenu<T> extends HookWidget {
  const _DropdownMenu({
    required this.link,
    required this.triggerKey,
    required this.items,
    required this.value,
    required this.width,
    required this.markerFor,
    required this.tint,
    required this.onSelected,
    required this.onDismiss,
  });

  final LayerLink link;
  final GlobalKey triggerKey;
  final List<SonicItem<T>> items;
  final T? value;
  final double? width;
  final String? Function(T)? markerFor;
  final Color? tint;
  final ValueChanged<T> onSelected;
  final VoidCallback onDismiss;

  // Account for the full option, including its source marker when present.
  double _contentWidth(double minWidth, TextScaler textScaler) {
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: .ltr,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final maxLabel = items.fold(0.0, (widest, item) {
      final marker = markerFor?.call(item.value);
      final markerWidth = marker == null
          ? 0.0
          : measure(marker, _SonicMenuItem.markerStyle) +
                _SonicMenuItem.markerGap +
                2 * _SonicMenuItem.markerInset;
      return math.max(
        widest,
        measure(item.label, AppText.menuItem) + markerWidth,
      );
    });

    return math.max(minWidth, maxLabel + 44);
  }

  // The list's natural height: one row per item, a menu-text line plus the
  // row's 10-px top and bottom padding.
  double _listHeight(TextScaler textScaler) {
    final painter = TextPainter(
      text: const TextSpan(text: 'Ag', style: AppText.menuItem),
      textDirection: .ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();

    final rowHeight = painter.height + 20;

    painter.dispose();

    return items.length * rowHeight;
  }

  // The trigger's rect on screen as last laid out; null before its layout.
  Rect? _triggerRect() {
    final box = triggerKey.currentContext?.findRenderObject() as RenderBox?;

    if (box == null || !box.attached || !box.hasSize) return null;

    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = SonicMetrics.of(context).isCompact;
    final screen = MediaQuery.sizeOf(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final trigger = useState(_triggerRect());

    // The follower tracks the trigger's position by itself, but the placement
    // (side, height, shift) was worked out for where the trigger was. After
    // each frame, place the menu again if the trigger moved: the keyboard
    // closed and the dialog re-centred, the phone rotated. The menu stays
    // open; closing it here would kill a menu opened while a field blurs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;

      final now = _triggerRect();

      if (now != null && now != trigger.value) trigger.value = now;
    });

    final triggerRect = trigger.value;
    final textScaler = MediaQuery.textScalerOf(context);
    final menuWidth = math.min(
      width ?? _contentWidth(triggerRect?.width ?? 220, textScaler),
      screen.width - 2 * _menuMargin,
    );

    final placement = triggerRect == null
        ? (isAbove: false, maxHeight: _menuMaxHeight, dx: 0.0)
        : placeDropdownMenu(
            trigger: triggerRect,
            screen: screen,
            bottomInset: bottomInset,
            menuWidth: menuWidth,
            contentHeight: _listHeight(textScaler),
          );

    // Compact (phones): system or browser Back closes the open menu instead
    // of popping the dialog or page under it (every pop entry on the route
    // hears it; this one only ever closes). Regular keeps today's behaviour:
    // Back and Escape pop the route, menu and all.
    return PopScope(
      canPop: !isCompact,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onDismiss();
      },
      child: Stack(
        children: [
          // outside-tap barrier
          Positioned.fill(
            child: GestureDetector(behavior: .opaque, onTap: onDismiss),
          ),
          CompositedTransformFollower(
            link: link,
            targetAnchor: placement.isAbove ? .topLeft : .bottomLeft,
            followerAnchor: placement.isAbove ? .bottomLeft : .topLeft,
            offset: Offset(
              placement.dx,
              placement.isAbove ? -_menuGap : _menuGap,
            ),
            // Shrink-wrapped, so a bottom anchor means the menu's own bottom
            // edge (an expanding Align would anchor the screen's).
            child: Align(
              alignment: .topLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: SizedBox(
                width: menuWidth,
                child: SonicSurface(
                  radius: 11,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: placement.maxHeight),
                    child: SingleChildScrollView(
                      // Never the route's PrimaryScrollController: the work
                      // area under the menu already uses it.
                      primary: false,
                      child: Column(
                        mainAxisSize: .min,
                        children: [
                          for (final it in items)
                            _SonicMenuItem(
                              label: it.label,
                              marker: markerFor?.call(it.value),
                              tint: tint,
                              isSelected: it.value == value,
                              onTap: () => onSelected(it.value),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SonicMenuItem extends StatelessWidget {
  const _SonicMenuItem({
    required this.label,
    required this.marker,
    required this.tint,
    required this.isSelected,
    required this.onTap,
  });

  static final markerStyle = AppText.uiHint.copyWith(
    fontSize: 10,
    fontWeight: FontWeight.w600,
  );
  static const markerGap = 8.0;
  static const markerInset = 6.0;

  final String label;
  final String? marker;
  final Color? tint;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      label,
      maxLines: 1,
      overflow: .ellipsis,
      style: AppText.menuItem.copyWith(
        color: isSelected
            ? tint ?? const Color(0xFFF2AC52)
            : const Color(0xFFD8D3C8),
      ),
    );
    final source = marker;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: isSelected
                ? tint?.withValues(alpha: 0.15) ?? const Color(0x24E07405)
                : const Color(0x00000000),
          ),
          child: source == null
              ? title
              : LayoutBuilder(
                  builder: (_, option) => Row(
                    children: [
                      Expanded(child: title),
                      const SizedBox(width: markerGap),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: option.maxWidth / 2,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Palette.surfaceMuted,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: markerInset,
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  for (final (index, tag)
                                      in source.split(' · ').indexed) ...[
                                    if (index > 0) const TextSpan(text: ' · '),
                                    TextSpan(
                                      text: tag,
                                      style: TextStyle(
                                        color: switch (tag) {
                                          'CFW' => Palette.cfw,
                                          'User Clone' => Palette.clone,
                                          'User IR' => Palette.ir,
                                          _ => Palette.textMuted,
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              maxLines: 1,
                              overflow: .ellipsis,
                              style: markerStyle,
                            ),
                          ),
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

/// The dropdown-menu backdrop — a dark gradient panel with a hairline border and
/// drop shadow. Reused for popup surfaces (the dropdown menu and dialogs) so
/// they all share the same "plate".
class SonicSurface extends StatelessWidget {
  const SonicSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(6),
    this.radius = 13,
    this.frosted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final glass =
        frosted && !(MediaQuery.maybeOf(context)?.highContrast ?? false);
    final surface = Container(
      padding: padding,
      clipBehavior: .antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: glass ? null : Palette.surface,
        gradient: glass
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Palette.surfaceMuted.withValues(alpha: 0.88),
                  Palette.surface.withValues(alpha: 0.68),
                ],
              )
            : null,
        border: Border.all(
          color: glass
              ? Palette.textPrimary.withValues(alpha: 0.14)
              : Palette.border,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            offset: Offset(0, 12),
            blurRadius: 26,
          ),
        ],
      ),
      child: child,
    );
    return glass
        ? ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: surface,
            ),
          )
        : surface;
  }
}

/// A Material-free loading spinner: a rotating accent arc. Replaces
/// `CircularProgressIndicator` / `LinearProgressIndicator` in the kit.
class SonicSpinner extends HookWidget {
  const SonicSpinner({super.key, this.size = 26, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(
      duration: const Duration(milliseconds: 900),
    );

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    useEffect(() {
      if (reduceMotion) {
        controller.stop();
      } else {
        controller.repeat();
      }
      return null;
    }, [reduceMotion]);

    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => CustomPaint(
          painter: _SpinnerPainter(
            turns: controller.value,
            color: color ?? Palette.accent,
          ),
        ),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  const _SpinnerPainter({required this.turns, required this.color});

  final double turns;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.shortestSide * 0.12;

    canvas.drawArc(
      rect.deflate(stroke),
      turns * 2 * math.pi,
      math.pi * 1.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) =>
      oldDelegate.turns != turns || oldDelegate.color != color;
}

/// A Material-free icon button: a tappable [Icon] with no ripple. Dims when
/// [onPressed] is null.
/// A tooltip that also works when a control is embedded without a Navigator.
class SonicTip extends HookWidget {
  const SonicTip({super.key, required this.message, required this.child});
  final String message;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final footer = HoverTipHost.maybeOf(context);
    final delay = useRef<Timer?>(null);
    final expiry = useRef<Timer?>(null);
    void clear() {
      delay.value?.cancel();
      expiry.value?.cancel();
      if (footer?.value == message) footer?.value = null;
    }

    useEffect(() => clear, [footer, message]);
    final childKey = useMemoized(GlobalKey.new);
    Widget target = Semantics(
      tooltip: message,
      child: KeyedSubtree(key: childKey, child: child),
    );
    if (Overlay.maybeOf(context) != null) {
      target = TooltipVisibility(
        visible: footer == null,
        child: Tooltip(
          richMessage: WidgetSpan(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: SonicSurface(
                frosted: true,
                radius: 8,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Text(
                  message,
                  style: AppText.hoverTip.copyWith(color: Palette.textPrimary),
                ),
              ),
            ),
          ),
          triggerMode: TooltipTriggerMode.manual,
          excludeFromSemantics: true,
          padding: EdgeInsets.zero,
          decoration: const BoxDecoration(color: Color(0x00000000)),
          waitDuration: const Duration(milliseconds: 600),
          showDuration: const Duration(seconds: 10),
          preferBelow: true,
          verticalOffset: 20,
          child: target,
        ),
      );
    }
    return MouseRegion(
      onEnter: (_) {
        delay.value = Timer(const Duration(milliseconds: 600), () {
          if (footer != null) footer.value = message;
        });
        expiry.value = Timer(const Duration(seconds: 10), () {
          if (footer?.value == message) footer?.value = null;
          if (footer == null) Tooltip.dismissAllToolTips();
        });
      },
      onExit: (_) => clear(),
      child: target,
    );
  }
}

class SonicIconButton extends HookWidget {
  const SonicIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 22,
    this.targetSize = 44,
    this.label,
    this.caption,
    this.color,
    this.padding = const EdgeInsets.all(8),
  });

  final IconData icon;
  final String? label;
  final String? caption;
  final VoidCallback? onPressed;
  final double size;
  final double targetSize;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final hover = useState(false);
    final focus = useState(false);
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowHoverHighlight: (v) => hover.value = v,
        onShowFocusHighlight: (v) => focus.value = v,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed?.call();
              return null;
            },
          ),
        },
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Container(
              constraints: BoxConstraints(
                minWidth: targetSize,
                minHeight: targetSize,
              ),
              padding: padding,
              decoration: BoxDecoration(
                color: hover.value ? Palette.surfaceMuted : null,
                borderRadius: BorderRadius.circular(9),
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: focus.value ? Palette.accent : const Color(0x00000000),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      icon,
                      size: size,
                      color: color ?? Palette.textPrimary,
                    ),
                  ),
                  if (caption != null) ...[
                    const SizedBox(height: 2),
                    ExcludeSemantics(
                      child: Text(
                        caption!,
                        style: AppText.uiHint.copyWith(
                          fontSize: 12,
                          height: 1.1,
                          color: color ?? Palette.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return label == null ? button : SonicTip(message: label!, child: button);
  }
}

/// Transparent, hit-testable space around [child] that forwards taps to
/// [onTap]: it grows a touch target without changing the look. [child] keeps
/// its own gestures (an inner button still wins its own taps). [padding] must
/// be carved from space the layout already reserves, so nothing moves. A null
/// [onTap] leaves the space inert: taps fall through to whatever lies under
/// it, exactly as before, so a target can grow in one layout only while the
/// tree stays the same in both.
class SonicHitArea extends StatelessWidget {
  const SonicHitArea({
    super.key,
    required this.onTap,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final VoidCallback? onTap;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: onTap != null ? .opaque : .deferToChild,
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A drag-handle grip: an 8×2 array of small tactile dots. Shared by the
/// reorderable module cards and the dev-console resize divider so both read the
/// same. [isVisible] false keeps the footprint but paints no dots (fixed cards).
class DragGrip extends StatelessWidget {
  const DragGrip({super.key, this.isVisible = true});

  final bool isVisible;

  @override
  Widget build(BuildContext context) {
    Widget dot() => Container(
      width: 2,
      height: 2,
      margin: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        shape: .circle,
        color: isVisible ? const Color(0xFF6E675D) : const Color(0x00000000),
      ),
    );

    Widget row() =>
        Row(mainAxisSize: .min, children: List.generate(8, (_) => dot()));

    return Column(mainAxisSize: .min, children: [row(), row()]);
  }
}
