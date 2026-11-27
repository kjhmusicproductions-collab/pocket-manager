List<int> parsePresetSetlist(String text) {
  final slots = <int>[];
  for (final raw in text.split(',')) {
    final part = raw.trim();
    if (part.isEmpty) continue;
    final range = part.split('-');
    if (range.length > 2) throw const FormatException('Use 1-10 or 1,3,7');
    final first = int.tryParse(range.first);
    final last = range.length == 1 ? first : int.tryParse(range.last);
    if (first == null || last == null || first < 1 || last > 50 || last < first) {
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
