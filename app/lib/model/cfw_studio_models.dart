import 'dart:math' as math;

import 'effect_definition.dart';
import 'effect_parameter.dart';

typedef CfwStudioModel = ({
  int module,
  int wireId,
  EffectDefinition definition,
});

const cfwStudioDelayWireId = 0x0b0000c0;

/// Model IDs, parameter slots, ranges and defaults from the public CFW
/// cfw_eq_models.json and cfw_fx_models.json. Sync/Trail uses the CFW 0.9.4+
/// two-bit encoding documented by the FX catalog and editor.
const cfwStudioModels = <int, CfwStudioModel>{
  504: (
    module: 5,
    wireId: 0x010000c0,
    definition: EffectDefinition(
      id: 504,
      name: 'Studio EQ',
      descriptionEn: 'Shelves, a sweepable mid band and low and high cuts.',
      params: [
        EffectParameter.knob('Low Cut', 6, 0, 0, 100),
        EffectParameter.knob('Bass', 0, 0, -12, 12, step: 0.5, unit: ' dB'),
        EffectParameter.knob('Mid Freq', 1, 0, -50, 50),
        EffectParameter.knob('Mid', 2, 0, -12, 12, step: 0.5, unit: ' dB'),
        EffectParameter.knob('Q', 3, 0, -50, 50),
        EffectParameter.knob('Treble', 4, 0, -12, 12, step: 0.5, unit: ' dB'),
        EffectParameter.knob('High Cut', 7, 100, 0, 100),
        EffectParameter.knob('Vol', 5, 50, 0, 100),
      ],
    ),
  ),
  751: (
    module: 7,
    wireId: cfwStudioDelayWireId,
    definition: EffectDefinition(
      id: 751,
      name: 'Studio Delay',
      descriptionEn: 'Digital delay with filters, modulation and ducking.',
      params: [
        EffectParameter.knob('Mix', 0, 30, 0, 100),
        EffectParameter.knob(
          'Time',
          1,
          400,
          20,
          1000,
          unit: ' ms',
          syncToggleAlgId: 7,
          syncMask: 2,
        ),
        EffectParameter.knob('F.Back', 2, 35, 0, 100),
        EffectParameter.knob('Low Cut', 3, 0, 0, 100),
        EffectParameter.knob('High Cut', 4, 100, 0, 100),
        EffectParameter.knob('Mod', 5, 0, 0, 100),
        EffectParameter.knob('Duck', 6, 0, 0, 100),
        EffectParameter(
          name: 'Sync / Trail',
          algId: 7,
          defaultValue: 0,
          widgetType: .select,
          options: ['Off', 'Trail', 'Sync', 'Both'],
        ),
      ],
    ),
  ),
  851: (
    module: 8,
    wireId: 0x0c0000c0,
    definition: EffectDefinition(
      id: 851,
      name: 'Studio Verb',
      descriptionEn: 'Reverb with decay, damping, modulation and filters.',
      params: [
        EffectParameter.knob('Mix', 0, 30, 0, 100),
        EffectParameter.knob('Mod', 1, 10, 0, 100),
        EffectParameter.knob('Decay', 2, 45, 0, 100),
        EffectParameter.knob('High Cut', 3, 100, 0, 100),
        EffectParameter.knob('Damp', 4, 30, 0, 100),
        EffectParameter.knob('Low Cut', 6, 0, 0, 100),
        EffectParameter(
          name: 'Trail',
          algId: 7,
          defaultValue: 0,
          widgetType: .toggle,
        ),
      ],
    ),
  ),
};

bool acceptsStudioValue(
  EffectParameter parameter,
  num value,
  Map<int, num> values,
) {
  if (!value.isFinite) return false;
  if (parameter.isTempoSynced(values)) {
    return value == value.round() && value >= 0 && value <= 10;
  }
  final min = parameter.min ?? 0;
  final max = parameter.max ?? (parameter.options?.length ?? 2) - 1;
  final steps = (value - min) / (parameter.step ?? 1);
  return value >= min && value <= max && (steps - steps.round()).abs() < 0.0001;
}

bool hasStudioDisplayScale(int effect, int parameter) =>
    switch ((effect, parameter)) {
      (504, 1 || 3 || 6 || 7) || (751, 3 || 4) || (851, 2 || 3 || 6) => true,
      _ => false,
    };

/// Knobs keep the raw control values and show the corresponding physical units.
String studioDisplayValue(int effect, int parameter, num value) {
  String frequency(num hz) => hz >= 999.5
      ? '${(hz / 1000).toStringAsFixed(hz >= 9995 ? 1 : 2)} kHz'
      : '${hz.round()} Hz';

  return switch ((effect, parameter)) {
    (504, 6) ||
    (751, 3) ||
    (851, 6) => value == 0 ? 'Off' : frequency(20 * math.pow(40, value / 100)),
    (504, 1) => frequency(800 * math.pow(2, 0.06 * value)),
    (504, 3) =>
      (0.7071 * math.pow(2, (value < 0 ? 0.024747 : 0.07) * value))
          .toStringAsFixed(2),
    (504, 7) =>
      value == 100 ? 'Off' : frequency(1000 * math.pow(2, 0.043219 * value)),
    (751, 4) =>
      value == 100 ? 'Off' : frequency(1000 * math.pow(10, value / 100)),
    (851, 3) => frequency(500 * math.exp(0.019947 * value)),
    (851, 2) => _decayLabel(0.3 * math.pow(20 / 0.3, value / 100)),
    _ => '$value',
  };
}

String _decayLabel(num seconds) =>
    '${seconds.toStringAsFixed(seconds < 1
        ? 2
        : seconds < 10
        ? 1
        : 0)} s';
