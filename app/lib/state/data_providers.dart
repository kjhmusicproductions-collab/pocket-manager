import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/cfw_display_catalog.dart';
import '../model/data_assets.dart';
import 'device_providers.dart';

/// Device data tables (effects, commands, modules, characters), loaded once.
final dataAssetsProvider = FutureProvider<DataAssets>((ref) async {
  final firmware = ref.watch(firmwareProfileProvider);
  final data = await DataAssets.load();
  return firmware == FirmwareProfile.pocketMasterCfw
      ? withCfwDisplayCatalog(data)
      : data;
});
