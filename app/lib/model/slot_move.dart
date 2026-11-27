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
