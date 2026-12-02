/// The firmware family selected by the user. The transport name is shared
/// with CFW and cannot prove the installed firmware.
enum FirmwareProfile { unconfirmed, stock133, pocketMasterCfw }

bool canWriteCompletePreset(FirmwareProfile profile) =>
    profile == FirmwareProfile.stock133;

String completePresetWriteBlockReason(
  FirmwareProfile profile,
) => switch (profile) {
  FirmwareProfile.stock133 => '',
  FirmwareProfile.pocketMasterCfw =>
    'Pocket Master CFW presets may contain scenes, extra models and settings that this editor cannot yet preserve. Full preset writes are paused; use the CFW editor for Save, reorder and restore.',
  FirmwareProfile.unconfirmed =>
    'Confirm Stock 1.3.3 or Pocket Master CFW in Settings before writing a User preset.',
};
