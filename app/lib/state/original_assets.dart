import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../model/preset_bundle.dart';
import 'device_providers.dart';

/// Retain successful uploads in this connection only. Do not store large audio
/// in preset localStorage or reuse a mapping for a different pedal/session.
final originalAssetsProvider = StateProvider<Map<int, BundleAsset>>((ref) {
  ref.watch(connectionStateProvider);
  ref.watch(deviceServiceProvider);
  return {};
});
