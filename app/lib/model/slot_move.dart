/// 插入位置使用清單邊界 0–50；不是另一個要交換的槽位。
/// 回傳「目的槽位 → 原始槽位」，只有受影響的連續範圍需要寫入。
Map<int, int> planSlotMove(int source, int boundary) {
  if (source < 1 || source > 50 || boundary < 0 || boundary > 50) {
    throw RangeError('Invalid User slot move');
  }
  final destination = boundary >= source ? boundary : boundary + 1;
  if (destination == source) return const {};
  final result = <int, int>{destination: source};
  if (destination < source) {
    for (var slot = destination + 1; slot <= source; slot++) {
      result[slot] = slot - 1;
    }
  } else {
    for (var slot = source; slot < destination; slot++) {
      result[slot] = slot + 1;
    }
  }
  return result;
}

/// Reorder only the User slots shown by Hide unused. Hidden hardware slots
/// retain their contents, even when the visible range has gaps. The boundary
/// is still a physical slot boundary (0–50), so a drop line never represents
/// an invisible destination.
Map<int, int> planVisibleSlotMove(
  int source,
  int boundary,
  List<int> visibleSlots,
) {
  if (source < 1 ||
      source > 50 ||
      boundary < 0 ||
      boundary > 50 ||
      visibleSlots.isEmpty ||
      visibleSlots.toSet().length != visibleSlots.length ||
      visibleSlots.any((slot) => slot < 1 || slot > 50) ||
      !visibleSlots.contains(source)) {
    throw RangeError('Invalid visible User slot move');
  }
  final slots = [...visibleSlots]..sort();
  final order = [...slots]..remove(source);
  final insertion = order.where((slot) => slot <= boundary).length;
  order.insert(insertion, source);
  return {
    for (var i = 0; i < slots.length; i++)
      if (slots[i] != order[i]) slots[i]: order[i],
  };
}
