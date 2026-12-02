import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';

import '../state/device_providers.dart';
import '../state/preset_io.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../theme/app_text.dart';
import 'sonic_controls.dart';

Future<void> showPresetExportDialog(BuildContext context) =>
    showSonicDialog<void>(
      context: context,
      builder: (_) => const PresetExportDialog(),
    );

class PresetExportDialog extends HookConsumerWidget {
  const PresetExportDialog({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final error = useState<String?>(null);
    final connected = ref.watch(connectionStateProvider);
    final current = ref.watch(currentPresetProvider);
    final slots = ref.watch(activeSetlistProvider);
    final firmware = ref.watch(firmwareProfileProvider);
    Future<void> run(Future<void> Function() action) async {
      busy.value = true;
      error.value = null;
      try {
        await action();
      } catch (e) {
        error.value = '$e';
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return PopScope(
      canPop: !busy.value,
      child: SonicDialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Export', style: AppText.uiTitle),
            const SizedBox(height: 8),
            const Text('Choose what to take with you.', style: AppText.uiBody),
            if (firmware != FirmwareProfile.stock133) ...[
              const SizedBox(height: 8),
              const Text(
                'Current export is diagnostic stock data only on CFW; it cannot be restored as a full preset. Use the CFW editor for complete preset and setlist backups.',
                style: AppText.uiHint,
              ),
            ],
            const SizedBox(height: 16),
            SonicButton(
              label:
                  'Current preset${current == null ? '' : ' · ${current.label}'}',
              onPressed: !busy.value && connected && current != null
                  ? () => run(() => exportPreset(ref))
                  : null,
            ),
            const SizedBox(height: 8),
            SonicButton(
              label: 'Active setlist · ${slots.length} presets',
              onPressed:
                  !busy.value &&
                      connected &&
                      firmware == FirmwareProfile.stock133 &&
                      !ref.watch(presetModifiedProvider)
                  ? () => run(() => exportUserSlots(ref, slots))
                  : null,
            ),
            const SizedBox(height: 12),
            Text(
              error.value ??
                  ref.watch(presetLoadStatusProvider) ??
                  'For all 50 User slots and original IR/NAM files, choose Backup.',
              style: AppText.uiHint,
            ),
            const SizedBox(height: 16),
            SonicButton(
              label: busy.value ? 'Exporting…' : 'Close',
              onPressed: busy.value ? null : () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
