import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart'; // Icons glyph font only
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../device/firmware_profile.dart';
import '../model/preset_ref.dart';
import '../model/preset_setlist.dart';
import '../state/device_providers.dart';
import '../state/names_providers.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'connection_controls.dart';
import 'fullscreen_button.dart';
import 'global_settings_dialog.dart';
import 'preset_manager_dialog.dart';
import 'preset_quick_picker.dart';
import 'preset_rail.dart';
import 'preset_range_dialog.dart';
import 'save_preset_dialog.dart';
import 'slot_exchange_dialog.dart';
import 'sonic_controls.dart';
import 'sonic_metrics.dart';
import 'window_controls.dart';

/// The title bar's "convex plastic" plate: a dark top-to-bottom gradient with a
/// specular top edge and a black lip. The compact preset drawer's header wears
/// the same plate, so the open drawer reads as part of the bar.
const topBarDecoration = BoxDecoration(
  color: Palette.surface,
  border: Border(bottom: BorderSide(color: Palette.border)),
);

/// Width of the compact title bar's leading slot. The compact preset drawer
/// floats its burger into this slot, above its sliding panel, so the button
/// never moves while the drawer opens or closes.
const drawerButtonSlotWidth = 48.0;

/// The SONICMASTER wordmark in the primary text colour: the regular title
/// bar's logo zone and the compact preset drawer's header.
class SonicLogo extends StatelessWidget {
  const SonicLogo({super.key});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: .min,
        children: [
          SvgPicture.asset(
            'assets/images/pocket_manager.svg',
            width: 26,
            height: 26,
          ),
          const SizedBox(width: 8),
          Text(
            'Pocket Manager',
            style: AppText.moduleTitle.copyWith(
              fontSize: 18,
              letterSpacing: 0.1,
              color: Palette.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// The shared "convex plastic" title bar spanning the rail and the work area:
/// branding over the rail, then the loaded preset, the actions and the
/// connection well over the work area. On desktop it also drags the window and
/// carries the window controls.
///
/// Compact: 48 px tall, an empty leading slot the preset drawer floats its
/// burger into instead of the logo zone, a preset well that gives way to the
/// actions, no console toggle and a connection well without its label.
///
/// The actions run on this widget's own ref and context, so an import or a
/// connect in flight survives anything that rebuilds the page around the bar.
class TopBar extends HookConsumerWidget {
  const TopBar({
    super.key,
    required this.isConsoleOpen,
    required this.onConsoleToggle,
  });

  /// Whether the debug console is docked open (tints its toggle).
  final bool isConsoleOpen;

  /// Opens or closes the debug console (debug builds only).
  final VoidCallback onConsoleToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = SonicMetrics.of(context);
    final isCompact = metrics.isCompact;
    final isConnected = ref.watch(connectionStateProvider);
    final current = ref.watch(currentPresetProvider);
    final isLoading = ref.watch(presetLoadingProvider);
    final names = ref.watch(presetNamesProvider);
    final isModified = ref.watch(presetModifiedProvider);

    final firmware = ref.watch(firmwareProfileProvider);
    final cfwSave = ref.watch(cfw115SessionProvider) && current?.bank == .user;
    final canSave = canWriteCompletePreset(firmware) || cfwSave;
    final save = SonicIconButton(
      icon: Icons.save,
      label: firmware == FirmwareProfile.pocketMasterCfw
          ? 'Save current User preset and Scenes'
          : 'Save current preset · Option-click for Save As',
      size: isCompact ? 22 : 16,
      targetSize: isCompact ? 44 : 32,
      padding: isCompact ? metrics.topBarIconPadding : const EdgeInsets.all(4),
      onPressed: !canSave || !isConnected || isLoading || current == null
          ? null
          : () async {
              final name =
                  ref.read(presetDraftNameProvider) ?? names[current] ?? '';
              if (cfwSave ||
                  current.bank != .user ||
                  !isModified ||
                  name.isEmpty ||
                  HardwareKeyboard.instance.isAltPressed) {
                await showSavePresetDialog(context);
              } else {
                await savePreset(ref, current.number, name);
              }
            },
    );
    final manager = SonicIconButton(
      icon: Icons.folder_copy_outlined,
      label: 'Preset Manager',
      targetSize: isCompact ? 44 : 34,
      padding: metrics.topBarIconPadding,
      onPressed: isLoading ? null : () => showPresetManager(context),
    );
    final well = (isConnected && current != null)
        ? _PresetWell(
            slot: current.label,
            name: ref.watch(presetDraftNameProvider) ?? names[current] ?? '',
            isModified: isModified,
            isCompact: isCompact,
            saveButton: save,
            onPrevious: isLoading
                ? null
                : () => _stepPreset(context, ref, previous: true),
            onNext: isLoading ? null : () => _stepPreset(context, ref),
            onPick: isLoading
                ? null
                : () async {
                    final preset = await showPresetQuickPicker(context);
                    if (preset == null ||
                        !context.mounted ||
                        !ref.read(connectionStateProvider) ||
                        preset == ref.read(currentPresetProvider)) {
                      return;
                    }
                    await pickPreset(context, ref, preset);
                  },
            onRename: isLoading
                ? null
                : () => showPresetRenameDialog(
                    context,
                    current,
                    ref.read(presetDraftNameProvider) ?? names[current] ?? '',
                  ),
          )
        : null;

    final toolbarKey = useMemoized(GlobalKey.new);
    final connectionKey = useMemoized(GlobalKey.new);
    final chromeKey = useMemoized(GlobalKey.new);
    final settings = SonicIconButton(
      icon: Icons.settings_outlined,
      label: 'Settings and open source credits',
      padding: metrics.topBarIconPadding,
      onPressed: isLoading
          ? null
          : () {
              if (isConnected) refreshGlobalSettings(ref);
              showSonicDialog<void>(
                context: context,
                builder: (_) => const GlobalSettingsDialog(),
              );
            },
    );
    return TopBarDragArea(
      child: SizedBox(
        height: metrics.topBarHeight,
        child: DecoratedBox(
          decoration: topBarDecoration,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final showStatus =
                  !isCompact && width >= (isDesktopWindow ? 1500 : 1200);
              final showConsole = kDebugMode && !isCompact && width >= 1280;
              final reserve =
                  math.max(
                    railWidth,
                    (showStatus ? 408.0 : 198.0) +
                        (isDesktopWindow ? 140 : 0) +
                        (showConsole ? 44 : 0),
                  ) +
                  8;
              final toolbarWidth = isCompact
                  ? math.max(
                      200.0,
                      width - 48 - 232 - (isDesktopWindow ? 140 : 0),
                    )
                  : math.min(446.0, math.max(292.0, width - 2 * reserve));
              final toolbar = KeyedSubtree(
                key: toolbarKey,
                child: SizedBox(
                  key: const ValueKey('preset-toolbar'),
                  width: toolbarWidth,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (isConnected && (!isCompact || width >= 900))
                        PresetRangeActions(compact: isCompact),
                      if (!isCompact || width >= 640) ...[
                        manager,
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child:
                            well ??
                            const Center(
                              child: Text(
                                'No preset selected',
                                style: AppText.uiHint,
                              ),
                            ),
                      ),
                    ],
                  ),
                ),
              );
              final connection = SonicHitArea(
                onTap: isCompact ? connectAction(context, ref) : null,
                child: SizedBox(
                  height: double.infinity,
                  child: Center(
                    widthFactor: 1,
                    child: SonicRecess(
                      radius: 8,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: ConnectionControls(
                        key: connectionKey,
                        hasStatusLabel: showStatus,
                      ),
                    ),
                  ),
                ),
              );
              final trailing = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showConsole)
                    SonicIconButton(
                      icon: Icons.terminal,
                      label: 'Developer console',
                      color: isConsoleOpen ? Palette.accent : null,
                      onPressed: onConsoleToggle,
                    ),
                  if (isCompact && width >= 640) const FullscreenButton(),
                  settings,
                  const SizedBox(width: 8),
                  connection,
                  if (isDesktopWindow) ...[
                    const SizedBox(width: 8),
                    WindowControls(key: chromeKey),
                  ],
                ],
              );
              if (isCompact) {
                return Row(
                  children: [
                    const SizedBox(width: drawerButtonSlotWidth),
                    Expanded(child: toolbar),
                    trailing,
                    const SizedBox(width: 8),
                  ],
                );
              }
              return Stack(
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: _LogoZone(),
                  ),
                  Center(child: toolbar),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: trailing,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The regular bar's branding zone: as wide as the rail below it, the logo
/// inset so it never crosses the rail/work-area divider.
class _LogoZone extends StatelessWidget {
  const _LogoZone();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: railWidth,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      alignment: Alignment.centerLeft,
      child: const SonicLogo(),
    );
  }
}

/// The loaded preset in a recessed well: its slot chip, its decoded name (if
/// any) and the unsaved-edits marker.
class _PresetWell extends HookWidget {
  const _PresetWell({
    required this.slot,
    required this.name,
    required this.isModified,
    required this.isCompact,
    this.saveButton,
    this.onRename,
    this.onPrevious,
    this.onNext,
    this.onPick,
  });

  final VoidCallback? onRename, onPrevious, onNext, onPick;
  final Widget? saveButton;
  final String slot;
  final String name;
  final bool isModified;

  /// Compact: the well sits in a bounded slot and its name gives way
  /// (ellipsizes) when the bar runs short. Regular lays the well out at its
  /// natural width (unbounded), where a Flexible would throw.
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final focused = useState(false);
    final hovered = useState(false);
    final nameText = Text(
      name,
      maxLines: 1,
      overflow: .ellipsis,
      style: AppText.presetTitle.copyWith(
        color: Palette.textPrimary,
        fontSize: isCompact ? 14 : null,
        fontWeight: isModified ? FontWeight.w800 : FontWeight.w600,
      ),
    );
    final nameBox = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: SonicTip(
        message: '$slot · $name · Choose preset',
        child: isCompact && MediaQuery.textScalerOf(context).scale(14) <= 14
            ? FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: nameText,
              )
            : nameText,
      ),
    );

    return SonicSurface(
      key: const ValueKey('current-preset-well'),
      radius: 12,
      frosted: true,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 3 : 6, vertical: 0),
      child: Row(
        mainAxisSize: .min,
        children: [
          if (!isCompact)
            SonicIconButton(
              icon: Icons.chevron_left,
              size: 18,
              label: 'Previous preset',
              targetSize: 32,
              padding: const EdgeInsets.all(2),
              onPressed: onPrevious,
            ),
          Expanded(
            child: Semantics(
              button: true,
              enabled: onPick != null,
              label: 'Choose preset · $slot $name',
              child: FocusableActionDetector(
                enabled: onPick != null,
                mouseCursor: onPick != null
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                onShowFocusHighlight: (value) => focused.value = value,
                onShowHoverHighlight: (value) => hovered.value = value,
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      onPick?.call();
                      return null;
                    },
                  ),
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onPick,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: hovered.value ? const Color(0x16FFFFFF) : null,
                      borderRadius: BorderRadius.circular(8),
                      border: focused.value
                          ? Border.all(color: Palette.accent)
                          : null,
                    ),
                    child: Center(
                      heightFactor: 1,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            flex: 2,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: PresetSlotChip(slot),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(flex: 4, child: nameBox),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!isCompact)
            SonicIconButton(
              icon: Icons.chevron_right,
              size: 18,
              label: 'Next preset',
              targetSize: 32,
              padding: const EdgeInsets.all(2),
              onPressed: onNext,
            ),
          SonicIconButton(
            icon: Icons.edit_outlined,
            label: 'Rename current preset',
            targetSize: isCompact ? 44 : 32,
            size: 16,
            padding: const EdgeInsets.all(4),
            onPressed: onRename,
          ),
          ?saveButton,
        ],
      ),
    );
  }
}

Future<void> _stepPreset(
  BuildContext context,
  WidgetRef ref, {
  bool previous = false,
}) async {
  final current = ref.read(currentPresetProvider);
  if (current == null || !ref.read(connectionStateProvider)) return;
  final PresetRef next;
  if (ref.read(useSetlistProvider) &&
      supportsConnectedLiveControl(ref.read(firmwareProfileProvider))) {
    next = PresetRef(
      .user,
      nextSetlistSlot(
        ref.read(activeSetlistProvider),
        current.bank == .user ? current.number : null,
        previous: previous,
      ),
    );
  } else {
    final all = PresetRef.all();
    next = all[(all.indexOf(current) + (previous ? -1 : 1)) % all.length];
  }
  await pickPreset(context, ref, next);
}
