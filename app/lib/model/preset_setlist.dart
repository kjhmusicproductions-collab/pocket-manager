import 'preset_ref.dart';

List<int> parsePresetSetlist(String text) {
  final slots = <int>[];
  for (final raw in text.split(',')) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final range = part.split('-');
    if (range.length > 2) throw const FormatException('Use 1-10 or 1,3,7');
    final first = int.tryParse(range.first);
    final last = range.length == 1 ? first : int.tryParse(range.last);
    if (first == null ||
        last == null ||
        first < 1 ||
        last > 50 ||
        last < first) {
      throw const FormatException('User slots must be 1–50');
    }
    for (var n = first; n <= last; n++) {
      if (slots.contains(n)) {
        throw const FormatException('Each slot may appear only once');
      }
      slots.add(n);
    }
  }
  if (slots.isEmpty) {
    throw const FormatException('Choose at least one User slot');
  }
  return slots;
}

int nextSetlistSlot(List<int> slots, int? current, {bool previous = false}) {
  if (slots.isEmpty) throw const FormatException('Setlist is empty');
  final index = current == null ? -1 : slots.indexOf(current);
  if (index < 0) return previous ? slots.last : slots.first;
  return slots[(index + (previous ? -1 : 1)) % slots.length];
}

/// A physical +1/-1 step can wrap within User bank or cross the global banks.
/// Arbitrary direct program changes are left alone. App must remain connected.
PresetRef? redirectedHardwareSetlistStep(
  List<int> slots,
  PresetRef? from,
  PresetRef incoming,
) {
  if (from == null || from.bank != .user || slots.isEmpty) return null;
  final next = PresetRef(.user, from.number % 50 + 1);
  final previous = PresetRef(.user, (from.number + 48) % 50 + 1);
  final global = PresetRef.all();
  final at = global.indexOf(from);
  final forward =
      incoming == next || incoming == global[(at + 1) % global.length];
  final backward =
      incoming == previous ||
      incoming == global[(at + global.length - 1) % global.length];
  if (!forward && !backward) return null;
  final target = PresetRef(
    .user,
    nextSetlistSlot(slots, from.number, previous: backward),
  );
  return target == incoming ? null : target;
}
