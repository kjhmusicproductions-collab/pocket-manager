import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'; // re-exports Matrix4 (vector_math)
import 'package:flutter_hooks/flutter_hooks.dart';

import '../model/slider_nudge.dart';
import '../theme/app_colors.dart';
import 'sonic_controls.dart' show SonicTip;
import 'sonic_field.dart';
import 'sonic_metrics.dart';

/// A rotary knob reproducing the pedal's VOL/VALUE scalloped encoder. Vertical
/// drag / scroll / double-tap-to-type edit the [value]; reports via [onChanged].
///
/// Pointer kinds get their own recognizers, so a knob shares input with the
/// scroll views around it: a mouse or trackpad pans it as on desktop, a touch
/// or stylus drag turns it (see [isHoldToTurnOnTouch]), and a mouse-wheel tick
/// over it nudges it without also scrolling the page. A trackpad swipe on the
/// web scrolls the page and nudges the knob, as before.
class KnobControl extends HookWidget {
  const KnobControl({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.label,
    required this.onChanged,
    this.unit,
    this.displayValue,
    this.resetValue,
    this.isEnabled = true,
    this.size = 120,
    this.isHoldToTurnOnTouch = false,
  });

  // Pixels of vertical drag that span the whole [min,max] range. One tunable:
  // lower = more sensitive. Shift multiplies it (fine-tune).
  static const double _travelPx = 250;

  /// The pointers that turn a knob by a vertical drag (or a hold, then a drag)
  /// instead of a pan: fingers and pens, plus unknown kinds.
  static const Set<PointerDeviceKind> _touchDevices = {
    .touch,
    .stylus,
    .invertedStylus,
    .unknown,
  };

  /// How long a finger rests on a hold-to-turn knob before it turns.
  static const Duration _holdToTurnDelay = Duration(milliseconds: 200);

  final num? resetValue;
  final num value;
  final num min;
  final num max;
  final num step;
  final String label;
  final String? unit;
  final String Function(num)? displayValue;
  final ValueChanged<num> onChanged;
  final bool isEnabled;
  final double size;

  /// Touch only: the knob turns after a 200-ms hold instead of on the first
  /// drag, so a flick that starts on it scrolls the list it sits in. For knobs
  /// inside scrolling lists that drive live output levels (the drawer's Master
  /// Vol, the Settings knobs). Mouse and trackpad are unaffected.
  final bool isHoldToTurnOnTouch;

  @override
  Widget build(BuildContext context) {
    final isEditing = useState(false);
    final optionAtPointerDown = useRef(false);
    final lastDialTap = useRef<DateTime?>(null);
    final lastDialPosition = useRef<Offset?>(null);
    final dragValue = useState<double>(0); // unsnapped accumulator (no drift)
    // The hold-to-turn drag's last offset (dy); null until its first move.
    final holdDy = useRef<double?>(null);
    final controller = useTextEditingController();
    final editorFocus = useFocusNode();
    final dialFocus = useFocusNode();
    final wheelArmed = useState(false);
    final metrics = SonicMetrics.of(context);

    // One step of vertical travel, shared by every pointer kind: up increases
    // ([dy] is +down, so negate). Shift = fine-tune (~4× slower); read
    // per-update so mid-drag toggling is smooth.
    void turnBy(double dy) {
      if (!isEnabled) return;

      final travel = HardwareKeyboard.instance.isShiftPressed
          ? _travelPx * 4
          : _travelPx;

      dragValue.value = dragLinearStep(dragValue.value, -dy, min, max, travel);
      onChanged(snapToStep(dragValue.value, step));
    }

    void dragStart(DragStartDetails d) {
      lastDialTap.value = null;
      dragValue.value = value.toDouble();
    }

    void dragUpdate(DragUpdateDetails d) => turnBy(d.delta.dy);

    void holdStart(LongPressStartDetails d) {
      dragValue.value = value.toDouble();
      holdDy.value = null;
    }

    // A long press reports its offset from the press point, not a delta. That
    // offset includes the finger's drift while it rested (up to the touch
    // slop), so the first move after the hold only sets the baseline: the
    // drift never turns the knob.
    void holdUpdate(LongPressMoveUpdateDetails d) {
      final dy = d.offsetFromOrigin.dy;
      final last = holdDy.value;

      holdDy.value = dy;

      if (last != null) turnBy(dy - last);
    }

    void onSignal(PointerSignalEvent e) {
      if (!isEnabled ||
          !wheelArmed.value ||
          !dialFocus.hasFocus ||
          e is! PointerScrollEvent ||
          e.scrollDelta.dy == 0) {
        return;
      }

      final direction = e.scrollDelta.dy < 0 ? 1 : -1;

      // The web sends a trackpad two-finger swipe as scroll signals (native
      // sends pan-zoom). Keep today's path for it: nudge without claiming the
      // signal, so a scroll view that can move still scrolls. Firefox reports
      // a trackpad as a mouse, so there a swipe acts as a wheel.
      if (e.kind == .trackpad) {
        onChanged(nudge(value, step, direction, min, max));

        return;
      }

      // Through the resolver: the knob is the innermost claimant, so it wins
      // the tick and an enclosing scroll view (the work area, the drawer or
      // Settings list) no longer scrolls on the same tick.
      GestureBinding.instance.pointerSignalResolver.register(
        e,
        (_) => onChanged(nudge(value, step, direction, min, max)),
      );
    }

    // Touch, stylus and unknown pointers. Default: a vertical drag. It has the
    // scroll view's own 18-px slop, and the knob, the innermost recognizer,
    // sees each move first, so a drag that starts on the knob turns it instead
    // of scrolling the page (the pan needs 36 px and always lost on touch).
    // Hold-to-turn: a 200-ms long press instead; a quick flick moves past the
    // slop first and goes to the scroll view. Only the recognizer differs.
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    final touchGestures = <Type, GestureRecognizerFactory>{
      if (isHoldToTurnOnTouch)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                duration: _holdToTurnDelay,
                supportedDevices: _touchDevices,
              ),
              (recognizer) => recognizer
                ..gestureSettings = gestureSettings
                ..onLongPressStart = isEnabled ? holdStart : null
                ..onLongPressMoveUpdate = isEnabled ? holdUpdate : null,
            )
      else
        VerticalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
              () => VerticalDragGestureRecognizer(
                supportedDevices: _touchDevices,
              ),
              (recognizer) => recognizer
                ..gestureSettings = gestureSettings
                ..onStart = isEnabled ? dragStart : null
                ..onUpdate = isEnabled ? dragUpdate : null,
            ),
    };

    void startEdit() {
      if (optionAtPointerDown.value && resetValue != null) {
        onChanged(resetValue!);
        return;
      }
      final text = '$value';

      // Compact (phones): open with the whole value selected, so the first
      // keystroke replaces it; a phone has no mouse and no selection toolbar
      // to select it by hand. selectAllOnFocus can't do it: the editor
      // autofocuses, and the SDK skips select-all for that internal focus.
      // Regular keeps today's caret after the value.
      controller.value = TextEditingValue(
        text: text,
        selection: metrics.isCompact
            ? TextSelection(baseOffset: 0, extentOffset: text.length)
            : TextSelection.collapsed(offset: text.length),
      );
      isEditing.value = true;
    }

    void commit() {
      // Compact (phones): a decimal comma from the keyboard reads as a point.
      final v = parseSliderValue(
        controller.text,
        min,
        max,
        step,
        isDecimalCommaAccepted: metrics.isCompact,
      );

      if (isEditing.value) isEditing.value = false;

      if (v != null) onChanged(v);
    }

    void cancel() {
      if (isEditing.value) isEditing.value = false;
    }

    // Compact (phones): an editor that loses its focus commits. Closing the
    // drawer or showing the rotate prompt takes focus away without a tap, so
    // the tap-outside commit never fires. Regular keeps today's behaviour.
    // Re-subscribed every build, so it calls the current commit; isEditing
    // guards the blur that follows a Done (which committed already).
    useEffect(() {
      void onFocusChange() {
        if (metrics.isCompact && isEditing.value && !editorFocus.hasFocus) {
          commit();
        }
      }

      editorFocus.addListener(onFocusChange);

      return () => editorFocus.removeListener(onFocusChange);
    });

    void dialTap(TapUpDetails details) {
      if (optionAtPointerDown.value && resetValue != null) {
        lastDialTap.value = null;
        onChanged(resetValue!);
        return;
      }
      final now = DateTime.now();
      final previous = lastDialTap.value;
      final position = lastDialPosition.value;
      if (previous != null &&
          now.difference(previous) <= const Duration(milliseconds: 300) &&
          position != null &&
          (position - details.globalPosition).distance < 18) {
        lastDialTap.value = null;
        startEdit();
      } else {
        lastDialTap.value = now;
        lastDialPosition.value = details.globalPosition;
      }
    }

    final knob = Focus(
      focusNode: dialFocus,
      onFocusChange: (focused) {
        if (!focused) wheelArmed.value = false;
      },
      child: MouseRegion(
        onExit: (_) => wheelArmed.value = false,
        cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: SizedBox(
          key: const Key('knob'),
          width: size,
          height: size,
          child: Listener(
            onPointerDown: (event) {
              if (isEnabled &&
                  (event.kind == PointerDeviceKind.mouse ||
                      event.kind == PointerDeviceKind.trackpad)) {
                wheelArmed.value = true;
                dialFocus.requestFocus();
              }
            },
            onPointerSignal: onSignal,
            // Mouse and trackpad keep today's pan: a precise pointer turns the
            // knob after 2 px, and a native trackpad two-finger swipe (pan-zoom,
            // 36-px pan slop) still loses to the scroll view's 18 px, so it
            // scrolls the page. The web sends that swipe as scroll signals,
            // which onSignal handles.
            child: GestureDetector(
              supportedDevices: {.mouse, if (wheelArmed.value) .trackpad},
              onTapUp: isEnabled ? dialTap : null,
              onPanStart: isEnabled ? dragStart : null,
              onPanUpdate: isEnabled ? dragUpdate : null,
              child: RawGestureDetector(
                gestures: touchGestures,
                child: CustomPaint(
                  painter: _KnobPainter(valueToRot(value, min, max)),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // The readout row: the dial's width, the value centred in it.
    final readout = isEditing.value
        ? SizedBox(
            width: size,
            child: Center(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): cancel,
                },
                child: SonicField(
                  controller: controller,
                  focusNode: editorFocus,
                  autofocus: true,
                  textAlign: .center,
                  style: metrics.knobValueStyle,
                  isRecessed: false,
                  padding: EdgeInsets.zero,
                  // Compact (phones): the number pad, signed where the range
                  // is, and no autocorrect or suggestion strip over a number.
                  // Regular keeps today's keyboard and entry options.
                  keyboardType: metrics.isCompact
                      ? numericKeyboardType(isSigned: min < 0)
                      : const TextInputType.numberWithOptions(decimal: true),
                  // The SDK default on the web and desktop, where the app
                  // runs: a re-tap after the field lost focus selects the
                  // value again.
                  selectAllOnFocus: true,
                  autocorrect: !metrics.isCompact,
                  enableSuggestions: !metrics.isCompact,
                  onSubmitted: (_) => commit(),
                  onTapOutside: (_) => commit(),
                ),
              ),
            ),
          )
        : GestureDetector(
            // Compact (touch): the whole row takes the double-tap, not just
            // the digits (~16x21 px on a phone). Regular keeps today's
            // digits-only target.
            behavior: metrics.isCompact ? .opaque : .deferToChild,
            onTap: isEnabled ? startEdit : null,
            onDoubleTap: isEnabled ? startEdit : null,
            child: SizedBox(
              width: size,
              child: Center(
                child: Text(
                  displayValue?.call(value) ?? '$value${unit ?? ''}',
                  style: metrics.knobValueStyle,
                ),
              ),
            ),
          );

    // A vertical cell — value on top, knob, name below — so cells sit side by
    // side in a Wrap like the knobs on a hardware unit.
    return SonicTip(
      message:
          '${displayValue == null ? 'Click the number or double-click the dial to type.' : 'Click the number to edit the pedal scale ($min to $max).'} Click the dial before scrolling; leaving it disarms scrolling. Shift-drag for fine adjustment.${resetValue == null ? '' : ' Option-click restores the loaded preset value.'}',
      child: Listener(
        onPointerDown: (_) =>
            optionAtPointerDown.value = HardwareKeyboard.instance.isAltPressed,
        child: Padding(
          padding: EdgeInsets.all(metrics.knobCellPadding),
          child: Column(
            mainAxisSize: .min,
            children: [
              readout,
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: knob,
              ),
              if (label.isNotEmpty)
                Text(label.toUpperCase(), style: metrics.knobLabelStyle),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared metal dial. The existing value mapping supplies a 0–300 degree
/// rotation; the face maps that fraction onto the visible 270 degree scale.
class _KnobPainter extends CustomPainter {
  _KnobPainter(this.rot);
  final double rot;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final c = Offset(s / 2, s / 2);
    final r = s * 0.34;
    final fraction = (rot / 300).clamp(0.0, 1.0);
    for (var i = 0; i <= 10; i++) {
      final a = (135 + 27 * i) * math.pi / 180;
      final direction = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        c + direction * (s * 0.425),
        c + direction * (s * 0.46),
        Paint()
          ..color = i / 10 <= fraction ? Palette.accent : Palette.border
          ..strokeWidth = math.max(1, s / 90)
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(
      c + Offset(0, s * 0.035),
      r,
      Paint()
        ..color = const Color(0x88000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF5B5C58), Color(0xFF131413)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r - 1.5,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.4),
          radius: 1.1,
          colors: [Color(0xFF41423E), Color(0xFF20211F), Color(0xFF151614)],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r * 0.82,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = const Color(0xFF454641),
    );
    final angle = (135 + fraction * 270) * math.pi / 180;
    final direction = Offset(math.cos(angle), math.sin(angle));
    canvas.drawLine(
      c + direction * (s * 0.15),
      c + direction * (s * 0.285),
      Paint()
        ..color = Palette.textPrimary
        ..strokeWidth = math.max(2, s * 0.026)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_KnobPainter old) => old.rot != rot;
}
