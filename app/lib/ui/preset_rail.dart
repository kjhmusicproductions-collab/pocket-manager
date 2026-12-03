import 'dart:async';

import 'package:flutter/material.dart'; // Icons glyph font only
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../device/firmware_profile.dart';
import '../model/command_library.dart';
import '../model/preset_ref.dart';
import '../model/slot_move.dart';
import '../state/device_providers.dart';
import '../state/layout_providers.dart';
import '../state/names_providers.dart';
import '../state/preset_manager.dart';
import '../state/preset_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'knob_control.dart';
import 'preset_range_dialog.dart';
import 'slot_exchange_dialog.dart';
import 'smart_gain_dialog.dart';
import 'sonic_controls.dart';
import 'sonic_field.dart';
import 'sonic_metrics.dart';
import 'unsaved_changes_dialog.dart';

const railWidth = 244.0;

TextStyle _railStyle(
  double size, {
  FontWeight w = FontWeight.w500,
  Color? color,
  double ls = 0,
}) => AppText.railHeader.copyWith(
  fontSize: size,
  fontWeight: w,
  color: color ?? Palette.railText,
  letterSpacing: ls,
);

/// A compact accent "chip" for a preset slot number (e.g. P01), shown in the
/// top bar and the preset list in place of a "P01:" text prefix.
class PresetSlotChip extends StatelessWidget {
  const PresetSlotChip(this.slot, {super.key});

  final String slot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: Palette.accent,
      ),
      child: Text(
        slot,
        style: AppText.railHeader.copyWith(
          color: Color(0xFFFFFFFF),
          height: 1.15,
        ),
      ),
    );
  }
}

/// One preset row in the rail's chip list: a [PresetSlotChip] plus the decoded
/// name (if any). Selected → orange border + tint; disabled → dimmed, no tap.
class PresetChip extends StatelessWidget {
  const PresetChip({
    super.key,
    required this.slot,
    this.name,
    required this.isSelected,
    required this.isEnabled,
    this.onTap,
    this.onRename,
    this.nameEditor,
    this.trailing,
  });

  final String slot;
  final String? name;
  final bool isSelected;
  final bool isEnabled;
  final VoidCallback? onTap;
  final VoidCallback? onRename;
  final Widget? nameEditor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final n = name;

    return SonicTip(
      message: (n != null && n.isNotEmpty)
          ? '$slot · $n — Click to load${onRename == null ? '' : ' · double-click the name to rename'}'
          : '$slot — Click to load',
      child: MouseRegion(
        cursor: isEnabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Opacity(
          opacity: isEnabled ? 1 : 0.4,
          child: GestureDetector(
            onTap: isEnabled ? onTap : null,
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: isSelected
                    ? const Color(0x33FF6B35)
                    : Color(0xFFFFFFFF).withValues(alpha: 0.05),
                border: Border.all(
                  color: isSelected ? Palette.accent : Color(0x00000000),
                ),
              ),
              child: Row(
                children: [
                  PresetSlotChip(slot),
                  if ((n != null && n.isNotEmpty) || nameEditor != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child:
                          nameEditor ??
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: isEnabled ? onTap : null,
                            onDoubleTap: isEnabled ? onRename : null,
                            child: Semantics(
                              label: n,
                              child: Text(
                                n ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _railStyle(14),
                              ),
                            ),
                          ),
                    ),
                  ] else
                    const Spacer(),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A Factory/User tab button; active → orange text + orange bottom border.
class RailTab extends StatelessWidget {
  const RailTab({
    super.key,
    required this.label,
    required this.isActive,
    this.onTap,
  });

  final String label;
  final bool isActive;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFF2A2A2A) : const Color(0xFF333333),
            border: Border(
              bottom: BorderSide(
                color: isActive ? Palette.accent : const Color(0xFF333333),
                width: 2,
              ),
            ),
          ),
          child: Text(
            label.toUpperCase(),
            style: _railStyle(
              11,
              color: isActive ? Palette.accent : Palette.railMuted,
              ls: 0.8,
            ),
          ),
        ),
      ),
    );
  }
}

/// A full-width rail button; primary → accent gradient, else neutral.
class RailButton extends StatelessWidget {
  const RailButton({
    super.key,
    required this.label,
    this.isPrimary = false,
    this.isEnabled = true,
    this.onTap,
  });

  final String label;
  final bool isPrimary;
  final bool isEnabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: isEnabled ? 1 : 0.45,
      child: GestureDetector(
        onTap: isEnabled ? onTap : null,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isPrimary
                  ? const [Palette.accent, Color(0xFFE0550A)]
                  : const [Color(0xFF4A4A4A), Color(0xFF3A3A3A)],
            ),
          ),
          child: Text(
            label.toUpperCase(),
            style: _railStyle(11, w: .w600, ls: 0.8),
          ),
        ),
      ),
    );
  }
}

/// The rail's panel: the work-area grey with a hairline right edge. The
/// compact preset drawer's panel wears it too.
const railDecoration = BoxDecoration(
  // TEMP swap: rail uses the work-area grey (was the #3A→#2A gradient).
  color: Color(0xFF272727),
  border: Border(right: BorderSide(color: Palette.railBorder)),
);

/// Loads [preset] once the unsaved-changes check passes, closing the compact
/// preset drawer on the way (Cancel keeps both the edits and the drawer).
///
/// Pass the PAGE's [context] and [ref]: the rail and the drawer unmount on a
/// layout flip, and [loadPreset] reads its ref after every await, so a pick
/// running on theirs would throw mid-load and leave presetLoadingProvider
/// stuck at true. Master Vol writes run on the page's ref too
/// ([PresetRail.onMasterVolume]): [setGlobalVolume] reads its ref after the
/// send.
Future<void> pickPreset(
  BuildContext context,
  WidgetRef ref,
  PresetRef preset,
) async {
  if (ref.read(presetModifiedProvider) &&
      !await showUnsavedChangesDialog(context)) {
    return; // user cancelled — keep edits
  }

  if (!context.mounted) return;

  ref.read(presetDrawerOpenProvider.notifier).state = false;
  await loadPreset(ref, preset);
}

/// The left sidebar: once connected, the master-volume knob plus the tabbed,
/// searchable preset chip list; the app footer in every state. The connection
/// status and Connect/Disconnect live in the top bar ([ConnectionControls]).
/// The compact layout shows the same pieces in its preset drawer.
class PresetRail extends ConsumerWidget {
  const PresetRail({
    super.key,
    required this.onPick,
    required this.onMasterVolume,
  });

  /// Called with the tapped row's preset; the page runs [pickPreset] on it.
  final ValueChanged<PresetRef> onPick;

  /// Called with each new Master Vol level; the page runs [setGlobalVolume]
  /// on it, on its own ref (see [pickPreset]).
  final ValueChanged<int> onMasterVolume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConnected = ref.watch(connectionStateProvider);

    return Container(
      width: railWidth,
      decoration: railDecoration,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          // Connect/Disconnect now lives in the top bar's device well; the rail
          // shows the master knob + preset browser only when connected.
          if (isConnected) ...[
            RailControls(onMasterVolume: onMasterVolume, onPick: onPick),
            // chip list
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                child: ListView(children: [PresetChipColumn(onPick: onPick)]),
              ),
            ),
          ] else
            const Spacer(),
        ],
      ),
    );
  }
}

/// The rail's fixed controls, top to bottom: the Master Vol knob, a hairline,
/// the Factory/User tabs and the preset search box.
class RailControls extends ConsumerWidget {
  const RailControls({
    super.key,
    this.isHoldToTurnOnTouch = false,
    this.searchScrollPadding = const EdgeInsets.all(20),
    required this.onMasterVolume,
    this.onPick,
  });

  /// Passed to the Master Vol knob: true inside the compact drawer's scroll
  /// list, so a flick that starts on the knob scrolls instead of changing the
  /// live master level.
  final bool isHoldToTurnOnTouch;

  /// The search field's [SonicField.scrollPadding]. The compact drawer gives
  /// it a deep bottom, so revealing the focused field shows the matches too.
  final EdgeInsets searchScrollPadding;

  /// Called with each new Master Vol level ([PresetRail.onMasterVolume]).
  final ValueChanged<int> onMasterVolume;
  final ValueChanged<PresetRef>? onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        _MasterVolume(
          isHoldToTurnOnTouch: isHoldToTurnOnTouch,
          onMasterVolume: onMasterVolume,
        ),
        // thin rail divider — same hairline as the footer's top border,
        // separating the master knob from the bank selector.
        Container(height: 1, color: Palette.railBorder),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: SonicButton(
            label: 'Smart Gain · coming soon',
            onPressed:
                const bool.fromEnvironment('SMART_GAIN_PREVIEW') &&
                    !ref.watch(presetLoadingProvider)
                ? () => showSmartGainDialog(context)
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: SonicButton(
                  label:
                      !supportsConnectedLiveControl(
                        ref.watch(firmwareProfileProvider),
                      )
                      ? 'Setlist Range · Paused'
                      : ref.watch(useSetlistProvider)
                      ? 'Setlist Range · On'
                      : 'Setlist Range · Off',
                  isAccent:
                      ref.watch(useSetlistProvider) &&
                      supportsConnectedLiveControl(
                        ref.watch(firmwareProfileProvider),
                      ),
                  onPressed:
                      ref.watch(presetLoadingProvider) ||
                          !supportsConnectedLiveControl(
                            ref.watch(firmwareProfileProvider),
                          )
                      ? null
                      : () => setSetlistEnabled(
                          ref,
                          !ref.read(useSetlistProvider),
                        ),
                ),
              ),
              SonicIconButton(
                icon: Icons.playlist_play_outlined,
                label: 'Edit setlist range',
                onPressed: () => showPresetRangeDialog(context),
              ),
            ],
          ),
        ),
        const _BankTabs(),
        // search — a grey recessed well (rail-toned), borderless. Extra top
        // padding gives a harmonious gap below the selector.
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          child: _PresetSearchField(scrollPadding: searchScrollPadding),
        ),
      ],
    );
  }
}

/// The master-volume knob: the pedal's global output level.
class _MasterVolume extends ConsumerWidget {
  const _MasterVolume({
    required this.isHoldToTurnOnTouch,
    required this.onMasterVolume,
  });

  final bool isHoldToTurnOnTouch;
  final ValueChanged<int> onMasterVolume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globalVol = ref.watch(globalVolumeProvider);
    final isLoading = ref.watch(presetLoadingProvider);
    final locked = ref.watch(masterVolumeLockProvider);

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          KnobControl(
            value: globalVol,
            min: 0,
            max: 100,
            step: 1,
            label: 'Master Vol',
            size: SonicMetrics.of(context).panelKnobSize,
            isEnabled: !isLoading && locked == null,
            isHoldToTurnOnTouch: isHoldToTurnOnTouch,
            onChanged: (v) => onMasterVolume(v.round()),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SonicIconButton(
              icon: locked == null
                  ? Icons.lock_open_outlined
                  : Icons.lock_outline,
              color: locked == null ? null : Palette.accent,
              label: locked == null
                  ? 'Lock Master Volume in the app and restore hardware changes while connected'
                  : 'Unlock Master Volume · locked at ${locked.volume}',
              onPressed: isLoading ? null : () => toggleMasterVolumeLock(ref),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Factory/User bank selector.
class _BankTabs extends ConsumerWidget {
  const _BankTabs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(presetTabProvider);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Center(
        child: SizedBox(
          width: 200,
          child: SonicSegmented<PresetBank>(
            isFlat: true,
            value: tab,
            isExpanded: true,
            height: SonicMetrics.of(context).isCompact ? 40 : 34,
            segments: const [
              (value: .factory, label: 'Factory'),
              (value: .user, label: 'User'),
            ],
            onChanged: (b) => ref.read(presetTabProvider.notifier).state = b,
          ),
        ),
      ),
    );
  }
}

/// The active bank's preset rows that match the search, in slot order.
/// [currentRowKey] tags the loaded preset's row while it is listed, so the
/// compact drawer can scroll it into view.
class PresetChipColumn extends HookConsumerWidget {
  const PresetChipColumn({super.key, required this.onPick, this.currentRowKey});
  final ValueChanged<PresetRef> onPick;
  final GlobalKey? currentRowKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connected = ref.watch(connectionStateProvider);
    final loading = ref.watch(presetLoadingProvider);
    final current = ref.watch(currentPresetProvider);
    final names = ref.watch(presetNamesProvider);
    final query = ref.watch(presetSearchProvider);
    final tab = ref.watch(presetTabProvider);
    final boundary = useState<int?>(null);
    final dragging = useState<PresetRef?>(null);
    final pointer = useRef<Offset?>(null);
    final rowPositions = useMemoized(
      () => {for (final preset in PresetRef.all()) preset: GlobalKey()},
    );
    final hideUnused = ref.watch(hideUnusedPresetsProvider);
    final firmware = ref.watch(firmwareProfileProvider);
    final activeSlots = ref.watch(activeSetlistProvider);
    final slots = PresetRef.all()
        .where(
          (p) =>
              p.bank == tab &&
              presetMatchesQuery(p, query, names) &&
              (!hideUnused ||
                  p.bank != PresetBank.user ||
                  activeSlots.contains(p.number)),
        )
        .toList();
    // 搜尋結果省略了中間槽位，無法明確表達順移範圍；清除搜尋後再拖曳。
    // Hide 或 Setlist Range 開啟時仍允許依實際槽位編號拖曳排序。
    final canDrag =
        connected &&
        !loading &&
        tab == PresetBank.user &&
        canWriteCompletePreset(firmware) &&
        query.trim().isEmpty;
    useEffect(() {
      if (dragging.value == null) return null;
      final timer = Timer.periodic(const Duration(milliseconds: 40), (_) {
        final scrollable = Scrollable.maybeOf(context);
        final box = scrollable?.context.findRenderObject();
        final pos = pointer.value;
        if (scrollable == null || box is! RenderBox || pos == null) return;
        final dy = box.globalToLocal(pos).dy;
        final delta = dy < 44
            ? -12.0
            : dy > box.size.height - 44
            ? 12.0
            : 0.0;
        if (delta != 0 && scrollable.position.hasContentDimensions) {
          scrollable.position.jumpTo(
            (scrollable.position.pixels + delta).clamp(
              scrollable.position.minScrollExtent,
              scrollable.position.maxScrollExtent,
            ),
          );
          // 捲動後即使滑鼠沒再動，插入線也必須跟著目前指標所在列更新。
          for (final entry in rowPositions.entries) {
            final row = entry.value.currentContext?.findRenderObject();
            if (row is! RenderBox || !row.hasSize) continue;
            final local = row.globalToLocal(pos);
            if (local.dy >= 0 && local.dy <= row.size.height) {
              boundary.value =
                  entry.key.number - (local.dy < row.size.height / 2 ? 1 : 0);
              break;
            }
          }
        }
      });
      return timer.cancel;
    }, [dragging.value]);

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        for (final (index, preset) in slots.indexed)
          _EditableSlotRow(
            positionKey: rowPositions[preset]!,
            key: ValueKey(preset),
            rowKey: preset == current ? currentRowKey : null,
            preset: preset,
            name: names[preset],
            selected: preset == current,
            enabled: connected && !loading,
            draggable: canDrag,
            visibleSlots: hideUnused
                ? List<int>.unmodifiable(slots.map((slot) => slot.number))
                : null,
            moveUpBoundary: index == 0 ? null : slots[index - 1].number - 1,
            moveDownBoundary: index == slots.length - 1
                ? null
                : slots[index + 1].number,
            lineBefore: boundary.value == preset.number - 1,
            lineAfter: preset == slots.last && boundary.value == preset.number,
            onPick: () => onPick(preset),
            onStart: () => dragging.value = preset,
            onEnd: () {
              dragging.value = null;
              boundary.value = null;
              pointer.value = null;
            },
            onHover: (position, before) {
              pointer.value = position;
              boundary.value = before ? preset.number - 1 : preset.number;
            },
            onDrop: (source) {
              final at = boundary.value;
              boundary.value = null;
              final mapping = at == null
                  ? const <int, int>{}
                  : hideUnused
                  ? planVisibleSlotMove(
                      source.number,
                      at,
                      slots.map((slot) => slot.number).toList(),
                    )
                  : planSlotMove(source.number, at);
              if (mapping.isNotEmpty) {
                showSlotMoveDialog(
                  context,
                  source: source.number,
                  boundary: at!,
                  visibleSlots: hideUnused
                      ? List<int>.unmodifiable(slots.map((slot) => slot.number))
                      : null,
                );
              }
            },
          ),
      ],
    );
  }
}

class _EditableSlotRow extends HookConsumerWidget {
  const _EditableSlotRow({
    super.key,
    required this.positionKey,
    required this.preset,
    required this.name,
    required this.selected,
    required this.enabled,
    required this.draggable,
    required this.visibleSlots,
    required this.moveUpBoundary,
    required this.moveDownBoundary,
    required this.lineBefore,
    required this.lineAfter,
    required this.onPick,
    required this.onStart,
    required this.onEnd,
    required this.onHover,
    required this.onDrop,
    this.rowKey,
  });
  final PresetRef preset;
  final String? name;
  final bool selected, enabled, draggable, lineBefore, lineAfter;
  final List<int>? visibleSlots;
  final int? moveUpBoundary, moveDownBoundary;
  final VoidCallback onPick, onStart, onEnd;
  final void Function(Offset position, bool before) onHover;
  final ValueChanged<PresetRef> onDrop;
  final GlobalKey? rowKey;
  final GlobalKey positionKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = useState(false);
    final controller = useTextEditingController();
    final boxKey = positionKey;
    void beginRename() {
      final firmware = ref.read(firmwareProfileProvider);
      if (!canWriteCompletePreset(firmware)) {
        ref.read(presetLoadStatusProvider.notifier).state =
            completePresetWriteBlockReason(firmware);
        return;
      }
      if (!enabled ||
          preset.bank != PresetBank.user ||
          ref.read(presetModifiedProvider)) {
        return;
      }
      controller.text = name ?? '';
      editing.value = true;
    }

    void commit() {
      final value = controller.text.trim();
      editing.value = false;
      if (value.isNotEmpty && value != name) {
        showRenameProgress(context, preset, value);
      }
    }

    return DragTarget<PresetRef>(
      onWillAcceptWithDetails: (details) =>
          draggable && details.data.bank == PresetBank.user,
      onMove: (details) {
        final box = boxKey.currentContext?.findRenderObject() as RenderBox?;
        if (box != null) {
          onHover(
            details.offset,
            box.globalToLocal(details.offset).dy < box.size.height / 2,
          );
        }
      },
      onAcceptWithDetails: (details) => onDrop(details.data),
      builder: (_, candidates, rejected) => Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            key: boxKey,
            child: PresetChip(
              key: rowKey,
              slot: preset.label,
              name: name,
              isSelected: selected,
              isEnabled: enabled,
              onTap: editing.value ? null : onPick,
              onRename: beginRename,
              nameEditor: editing.value
                  ? Focus(
                      onKeyEvent: (_, event) {
                        if (event.logicalKey == LogicalKeyboardKey.escape) {
                          editing.value = false;
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: SonicField(
                        controller: controller,
                        autofocus: true,
                        maxLength: 10,
                        isRecessed: false,
                        padding: EdgeInsets.zero,
                        onSubmitted: (_) => commit(),
                        onTapOutside: (_) => commit(),
                      ),
                    )
                  : null,
              trailing: preset.bank == PresetBank.user
                  ? Draggable<PresetRef>(
                      data: preset,
                      maxSimultaneousDrags: draggable && !editing.value ? 1 : 0,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      onDragStarted: onStart,
                      onDragEnd: (_) => onEnd(),
                      feedback: SizedBox(
                        width: railWidth - 20,
                        child: PresetChip(
                          slot: preset.label,
                          name: name,
                          isSelected: true,
                          isEnabled: true,
                          onTap: () {},
                        ),
                      ),
                      child: Focus(
                        onKeyEvent: (_, event) {
                          if (!draggable ||
                              event is! KeyDownEvent ||
                              !HardwareKeyboard.instance.isAltPressed) {
                            return KeyEventResult.ignored;
                          }
                          final up =
                              event.logicalKey == LogicalKeyboardKey.arrowUp;
                          final down =
                              event.logicalKey == LogicalKeyboardKey.arrowDown;
                          if (!up && !down) return KeyEventResult.ignored;
                          final boundary = up
                              ? moveUpBoundary
                              : moveDownBoundary;
                          if (boundary != null) {
                            showSlotMoveDialog(
                              context,
                              source: preset.number,
                              boundary: boundary,
                              visibleSlots: visibleSlots,
                            );
                          }
                          return KeyEventResult.handled;
                        },
                        child: SonicTip(
                          message:
                              !canWriteCompletePreset(
                                ref.watch(firmwareProfileProvider),
                              )
                              ? 'CFW uses its own preset order. Confirm Stock 1.3.3 in Settings for this grip, or reorder in the CFW editor.'
                              : draggable
                              ? 'Drag this grip to reorder. With Hide on, only visible slots move. Alt + Up/Down moves one visible slot.'
                              : 'Connect a device, clear search and wait for the current operation before reordering.',
                          child: Semantics(
                            label:
                                'Drag ${preset.label} to reorder. Alt plus Up or Down moves one slot.',
                            child: MouseRegion(
                              cursor: draggable
                                  ? SystemMouseCursors.grab
                                  : SystemMouseCursors.basic,
                              child: SizedBox(
                                key: ValueKey('slot-grip-${preset.number}'),
                                width: 32,
                                height: 44,
                                child: Icon(
                                  Icons.drag_indicator,
                                  size: 18,
                                  color: draggable
                                      ? Palette.railMuted
                                      : Palette.railMuted.withValues(
                                          alpha: 0.35,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
          if (lineBefore)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                key: ValueKey('slot-insert-${preset.number - 1}'),
                height: 3,
                color: Palette.accent,
              ),
            ),
          if (lineAfter)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                key: ValueKey('slot-insert-${preset.number}'),
                height: 3,
                color: Palette.accent,
              ),
            ),
        ],
      ),
    );
  }
}

/// The rail's persistent footer: the app name + version and author credit,
/// pinned to the bottom of the rail in every connection state. Reads the bundle
/// version at runtime, so it tracks the pubspec without a hardcoded string.
class RailFooter extends HookWidget {
  const RailFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final info = useFuture(useMemoized(PackageInfo.fromPlatform));
    final version = info.data?.version ?? '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Palette.railBorder)),
      ),
      child: Column(
        children: [
          Text(
            version.isEmpty
                ? 'Pocket Manager · TEST'
                : 'Pocket Manager · TEST $version',
            textAlign: .center,
            style: _railStyle(11, w: .w600, ls: 0.5),
          ),
          const SizedBox(height: 2),
          Text(
            'by KJH Productions',
            textAlign: .center,
            style: _railStyle(10, color: Palette.railMuted, ls: 0.5),
          ),
        ],
      ),
    );
  }
}

/// The rail's preset search box: a rail-toned recessed well with a leading
/// search glyph and a [SonicField] that pushes typed text into
/// [presetSearchProvider] (which drives the chip-list filter).
class _PresetSearchField extends HookConsumerWidget {
  const _PresetSearchField({required this.scrollPadding});

  final EdgeInsets scrollPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Seeded from the provider: the filter outlives this field (a mode flip
    // swaps rail and drawer, a reconnect remounts the browser block), and an
    // empty box over a filtered list reads as broken. The field stays the
    // provider's only writer.
    final controller = useTextEditingController(
      text: ref.read(presetSearchProvider),
    );

    return SonicRecess(
      radius: 8,
      colors: const [Color(0xFF1E1E1E), Color(0xFF2A2A2A)],
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: Color(0xFF9A9488)),
          const SizedBox(width: 8),
          Expanded(
            child: SonicField(
              controller: controller,
              hintText: 'Search presets',
              style: AppText.input.copyWith(
                color: Palette.railText,
                fontSize: 14,
              ),
              isRecessed: false,
              padding: const EdgeInsets.symmetric(vertical: 11),
              scrollPadding: scrollPadding,
              onChanged: (v) =>
                  ref.read(presetSearchProvider.notifier).state = v,
            ),
          ),
        ],
      ),
    );
  }
}
