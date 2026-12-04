/// The firmware family selected by the user. The transport name is shared
/// with CFW and cannot prove the installed firmware.
enum FirmwareProfile { unconfirmed, stock133, pocketMasterCfw }

bool canWriteCompletePreset(FirmwareProfile profile) =>
    profile == FirmwareProfile.stock133;

/// The existing IR/Clone upload packets and name limits were captured from
/// stock 1.3.3 only. CFW reformats these banks to ten slots with longer names.
bool canWriteStockAssetSlots(FirmwareProfile profile) =>
    profile == FirmwareProfile.stock133;

int documentedUserAssetSlots(FirmwareProfile profile) =>
    profile == FirmwareProfile.pocketMasterCfw ? 10 : 5;

/// These commands change only the current live selection or bypass state.
/// They do not serialize a preset, so CFW-only fields remain untouched.
/// The connection path already rejects unsupported devices. Firmware identity
/// is required for full writes, not these shared live commands; a device that
/// omits its CFW version marker must not lose Setlist or Bypass controls.
bool supportsConnectedLiveControl(FirmwareProfile _) => true;

String completePresetWriteBlockReason(
  FirmwareProfile profile,
) => switch (profile) {
  FirmwareProfile.stock133 => '',
  FirmwareProfile.pocketMasterCfw =>
    'Pocket Master CFW presets may contain scenes, extra models and settings that this editor cannot yet preserve. Full preset writes are paused; use the CFW editor for Save, reorder and restore.',
  FirmwareProfile.unconfirmed =>
    'Confirm Stock 1.3.3 or Pocket Master CFW in Settings before writing a User preset.',
};
