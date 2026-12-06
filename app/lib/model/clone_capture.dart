import 'dart:convert';

import 'preset_bundle.dart';

enum CloneCapture {
  fullRig('Full rig', 'Cab included. Audition with IR off.'),
  amp('Amp / preamp', 'Pair with a cabinet IR if needed.'),
  pedal('Single pedal', 'Pair with an amp and cabinet if needed.'),
  pedalAmp('Pedal + amp', 'Pair with a cabinet IR if needed.'),
  unknown('Capture type unknown', 'Check the source before choosing an IR.');

  const CloneCapture(this.label, this.advice);

  final String label;
  final String advice;

  /// NAM metadata can identify what was captured. A CLO or slot name cannot
  /// reliably tell whether the capture includes a cabinet.
  static CloneCapture fromAsset(BundleAsset asset) {
    if (!asset.name.toLowerCase().endsWith('.nam')) return unknown;
    try {
      final decoded = jsonDecode(utf8.decode(asset.bytes));
      if (decoded is! Map || decoded['metadata'] is! Map) return unknown;
      final type = decoded['metadata']['gear_type'];
      if (type is! String) return unknown;
      return switch (type.trim().toLowerCase().replaceAll('-', '_')) {
        'amp_cab' || 'amp_pedal_cab' || 'full_rig' => fullRig,
        'amp' || 'preamp' => amp,
        'pedal' => pedal,
        'pedal_amp' => pedalAmp,
        _ => unknown,
      };
    } on FormatException {
      return unknown;
    }
  }
}
