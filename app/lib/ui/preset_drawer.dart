import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart'; // Icons glyph font only
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../model/preset_ref.dart';
import '../state/device_providers.dart';
import '../state/layout_providers.dart';
import '../state/preset_providers.dart';
import '../theme/app_colors.dart';
import 'preset_manager_dialog.dart';
import 'preset_rail.dart';
import 'sonic_controls.dart';
import 'sonic_metrics.dart';
import 'top_bar.dart';

/// A foreground drawer anchored below the compact title bar. The opener
/// stays pinned while the panel reveals itself below the toolbar.
class PresetDrawer extends HookConsumerWidget {
  const PresetDrawer({
    super.key,
    required this.onPick,
    required this.onMasterVolume,
  });

  /// Called with the tapped row's preset; the page runs pickPreset on it.
  final ValueChanged<PresetRef> onPick;

  /// Called with each new Master Vol level; the page runs setGlobalVolume on
  /// it, on its own ref.
  final ValueChanged<int> onMasterVolume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = SonicMetrics.of(context);
    final isOpen = ref.watch(presetDrawerOpenProvider);
    final openingManager = useState(false);
    final duration =
        openingManager.value || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : sonicMotionDuration;
    final scrollController = useScrollController();
    final currentRowKey = useMemoized(() => GlobalKey(), const []);

    void close() => ref.read(presetDrawerOpenProvider.notifier).state = false;

    Future<void> openManager() async {
      openingManager.value = true;
      close();
      try {
        await showPresetManager(context, immediate: true);
      } finally {
        if (context.mounted) openingManager.value = false;
      }
    }

    // Each opening brings the loaded preset's row to about a third of the
    // list's height, unless it is already in full view or not listed (the
    // other bank, filtered out). Positions come from this frame's layout only.
    useEffect(() {
      if (!isOpen) return null;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = currentRowKey.currentContext?.findRenderObject();

        if (!context.mounted || row == null || !scrollController.hasClients) {
          return;
        }

        final position = scrollController.position;
        final viewport = RenderAbstractViewport.of(row);
        final isInView =
            position.pixels <= viewport.getOffsetToReveal(row, 0).offset &&
            position.pixels >= viewport.getOffsetToReveal(row, 1).offset;

        if (isInView) return;

        // The list's own position only: Scrollable.ensureVisible would also
        // move the app's sideways scroll view.
        unawaited(position.ensureVisible(row, alignment: 1 / 3));
      });

      return null;
    }, [isOpen]);

    // Back (on web: popstate -> popRoute -> maybePop) closes an open drawer. A
    // dialog above the page is popped first; a closed drawer lets Back through
    // (it leaves the app, as before). The route calls every PopScope on it, so
    // this only ever closes, never toggles.
    return PopScope(
      canPop: !isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: _Scrim(isOpen: isOpen, duration: duration, onTap: close),
          ),
          Positioned.fill(
            top: metrics.topBarHeight,
            child: ClipRect(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: railWidth,
                  height: double.infinity,
                  child: _DrawerPanel(
                    isOpen: isOpen,
                    duration: duration,
                    onOpenManager: openManager,
                    scrollController: scrollController,
                    currentRowKey: currentRowKey,
                    onPick: onPick,
                    onMasterVolume: onMasterVolume,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: drawerButtonSlotWidth,
            height: metrics.topBarHeight,
            child: const Center(child: _DrawerButton()),
          ),
        ],
      ),
    );
  }
}

/// The burger: opens and closes the drawer. It wears the title bar's icon
/// padding, a 38x46 target in the 48-px compact bar.
class _DrawerButton extends ConsumerWidget {
  const _DrawerButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpen = ref.watch(presetDrawerOpenProvider);
    return Semantics(
      button: true,
      label: 'Presets',
      expanded: isOpen,
      child: SonicIconButton(
        icon: Icons.menu,
        color: isOpen ? Palette.accent : null,
        padding: SonicMetrics.of(context).topBarIconPadding,
        onPressed: () {
          final drawer = ref.read(presetDrawerOpenProvider.notifier);

          drawer.state = !drawer.state;
        },
      ),
    );
  }
}

/// The dim over the rest of the app while the drawer is open. It swallows
/// every tap and drag on what it covers (title-bar actions included) and
/// closes the drawer on a tap.
class _Scrim extends StatelessWidget {
  const _Scrim({
    required this.isOpen,
    required this.duration,
    required this.onTap,
  });

  final bool isOpen;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !isOpen,
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: AnimatedOpacity(
          opacity: isOpen ? 1 : 0,
          duration: duration,
          curve: sonicMotionCurve,
          child: const ColoredBox(color: Palette.scrim),
        ),
      ),
    );
  }
}

/// The panel stays mounted to retain its scroll position. The closed panel
/// is clipped and excluded from pointer input, focus and semantics.
class _DrawerPanel extends StatelessWidget {
  const _DrawerPanel({
    required this.isOpen,
    required this.duration,
    required this.onOpenManager,
    required this.scrollController,
    required this.currentRowKey,
    required this.onPick,
    required this.onMasterVolume,
  });

  final bool isOpen;
  final Duration duration;
  final VoidCallback onOpenManager;
  final ScrollController scrollController;
  final GlobalKey currentRowKey;
  final ValueChanged<PresetRef> onPick;
  final ValueChanged<int> onMasterVolume;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !isOpen,
      child: ExcludeFocus(
        excluding: !isOpen,
        child: ExcludeSemantics(
          excluding: !isOpen,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: isOpen ? 1 : 0),
            duration: duration,
            curve: sonicMotionCurve,
            builder: (context, progress, child) => ClipRect(
              key: const ValueKey('preset-drawer-panel'),
              clipper: _DrawerReveal(progress),
              child: Transform.translate(
                offset: Offset(-12 * (1 - progress), 0),
                child: child,
              ),
            ),
            child: DecoratedBox(
              decoration: railDecoration,
              child: _DrawerBody(
                onOpenManager: onOpenManager,
                scrollController: scrollController,
                currentRowKey: currentRowKey,
                onPick: onPick,
                onMasterVolume: onMasterVolume,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerReveal extends CustomClipper<Rect> {
  const _DrawerReveal(this.progress);

  final double progress;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * progress, size.height);

  @override
  bool shouldReclip(_DrawerReveal oldClipper) =>
      progress != oldClipper.progress;
}

/// ONE scroll list: the rail's controls, its preset rows, then its footer,
/// pushed to the bottom while the list is shorter than the panel (the
/// footer alone while disconnected).
class _DrawerBody extends ConsumerWidget {
  const _DrawerBody({
    required this.onOpenManager,
    required this.scrollController,
    required this.currentRowKey,
    required this.onPick,
    required this.onMasterVolume,
  });

  final VoidCallback onOpenManager;
  final ScrollController scrollController;
  final GlobalKey currentRowKey;
  final ValueChanged<PresetRef> onPick;
  final ValueChanged<int> onMasterVolume;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConnected = ref.watch(connectionStateProvider);

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: scrollController,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: .spaceBetween,
            crossAxisAlignment: .stretch,
            children: [
              if (MediaQuery.sizeOf(context).width < 640)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                  child: SonicButton(
                    label: 'Preset Manager',
                    onPressed: ref.watch(presetLoadingProvider)
                        ? null
                        : onOpenManager,
                  ),
                ),
              if (isConnected)
                Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    RailControls(
                      isHoldToTurnOnTouch: true,
                      // Revealing the focused search reveals the list's
                      // height below it too (capped so the caret itself stays
                      // revealable): the matches show above the keyboard.
                      searchScrollPadding: EdgeInsets.fromLTRB(
                        20,
                        20,
                        20,
                        math.max(20, constraints.maxHeight - 64),
                      ),
                      onMasterVolume: onMasterVolume,
                      onPick: onPick,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: PresetChipColumn(
                        onPick: onPick,
                        currentRowKey: currentRowKey,
                      ),
                    ),
                  ],
                )
              else
                const SizedBox.shrink(),
              const RailFooter(),
            ],
          ),
        ),
      ),
    );
  }
}
