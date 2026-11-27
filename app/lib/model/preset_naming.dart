import '../protocol/preset_name_codec.dart';

/// Keep the actual on-device name identical to the name shown and exported.
String normalizedPresetName(PresetNameCodec codec, String name) =>
    codec.decode(codec.encodeForSave(name.trim()));

String suggestPresetName({String? draft, String? stored, String? amp}) {
  for (final value in [draft, stored, amp, 'My Tone']) {
    if (value != null && value.trim().isNotEmpty) {
      final ascii = value.replaceAll(RegExp(r'[^a-zA-Z0-9 _-]'), '').trim();
      if (ascii.isNotEmpty) {
        return ascii.substring(0, ascii.length.clamp(0, 10));
      }
    }
  }
  return 'My Tone';
}
