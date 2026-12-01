import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../design/components/gradient_fab.dart';
import '../design/tokens/app_breakpoints.dart';
import '../design/tokens/app_palette.dart';
import '../design/tokens/app_radius.dart';
import '../design/tokens/app_shadows.dart';
import '../design/tokens/app_spacing.dart';
import '../features/home_screen_widget/presentation/home_widget_bridge.dart';
import '../features/payment_capture/presentation/payment_popup_opener.dart';
import '../features/price_alerts/presentation/price_alert_watcher.dart';
import '../features/sync/presentation/live_data_refresher.dart';
import '../features/sync/presentation/sync_status_widgets.dart';
import '../features/workspace/application/workspace_providers.dart';
import '../features/workspace/domain/membership.dart';
import '../features/workspace/presentation/workspace_switcher_sheet.dart';
import 'destinations.dart';
import 'more_sheet.dart';
import 'quick_add_entry.dart';

/// The adaptive app shell (M1 audit §11, §14, §15).
///
/// - compact / medium → FinRoot Soft's floating toolbar: a white pill of round
///   buttons on the left (the main tabs + "More", which opens a sheet; the
///   active tab widens into a green-tint pill with its name) and the lime "+"
///   for Quick Add beside it on the right. Both sit in the bottom bar, not
///   over the content, so a screen's own "+ Tracker"-style button never
///   lands on them.
/// - expanded (tablet) → `NavigationRail` + Quick Add as the rail's leading
///   action; content gets the rest of the width for future split views.
///
/// One widget, one codebase — the layout switches on width, never on a build
/// flavor.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) => LiveDataRefresher(
    child: PriceAlertWatcher(
      child: PaymentPopupOpener(
        child: HomeWidgetBridge(child: _layout(context)),
      ),
    ),
  );

  Widget _layout(BuildContext context) {
    final size = AppBreakpoints.of(context);
    const destinations = AppDestination.values;

    if (size.showsRail) {
      final railExtended = AppBreakpoints.railExtendedAt(
        MediaQuery.sizeOf(context).width,
      );
      return Scaffold(
        body: Row(
          children: [
            _Rail(
              currentIndex: navigationShell.currentIndex,
              onSelected: _goBranch,
              destinations: destinations,
              extended: railExtended,
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                children: [
                  const SyncStatusBanner(),
                  Expanded(child: navigationShell),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: Column(
        children: [
          const SyncStatusBanner(),
          Expanded(child: navigationShell),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        onAdd: () => openQuickAdd(context),
        currentIndex: navigationShell.currentIndex,
        onSelected: (i) => destinations[i] == AppDestination.more
            ? showMoreSheet(context)
            : _goBranch(i),
        destinations: destinations,
      ),
    );
  }
}

/// Finds the phone dock (the toolbar pill) in tests.
const kBottomDockKey = ValueKey('bottom-dock');

/// Phones: FinRoot Soft's floating toolbar. A white pill with a soft shadow
/// holds the tabs; inactive tabs are muted icons, the active one widens into a
/// green-tint pill with its icon and name. The lime "+" sits on its own to the
/// right.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.onAdd,
    required this.currentIndex,
    required this.onSelected,
    required this.destinations,
  });

  final VoidCallback onAdd;
  final int currentIndex;
  final ValueChanged<int> onSelected;
  final List<AppDestination> destinations;

  static const double _item = 44;
  static const double _pad = 6;
  static const double _gap = 4;
  static const double _add = 56;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          14,
        ),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                // Without heightFactor an Align fills the height it is offered,
                // and the bottom-bar slot offers the whole screen: the dock
                // sat mid-screen and every page was 0px tall (0.1.27–0.1.32).
                heightFactor: 1,
                // On the narrowest phones (or with large text) the toolbar
                // scales down a touch instead of overflowing.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    key: kBottomDockKey,
                    decoration: ShapeDecoration(
                      color: palette.card,
                      shape: const StadiumBorder(),
                      shadows: AppShadows.lift(palette.shadow),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(_pad),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < destinations.length; i++) ...[
                            if (i > 0) const SizedBox(width: _gap),
                            _tab(i),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            _AddSlot(onAdd: onAdd),
          ],
        ),
      ),
    );
  }

  Widget _tab(int i) => _DockItem(
    destination: destinations[i],
    selected: i == currentIndex,
    onTap: () => onSelected(i),
  );
}

class _AddSlot extends StatelessWidget {
  const _AddSlot({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: 'Add a transaction',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: palette.lime,
          boxShadow: AppShadows.fab,
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onAdd,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: _BottomBar._add,
              child: Icon(Icons.add_rounded, size: 28, color: palette.onLime),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  static const _curve = Cubic(0.22, 1, 0.36, 1);
  static const _duration = Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    // Active: green-tint pill with the icon and name. Inactive: muted icon.
    final palette = context.palette;
    final fg = selected ? palette.accentText : palette.muted;
    final pill = AnimatedContainer(
      duration: _duration,
      curve: _curve,
      height: _BottomBar._item,
      constraints: const BoxConstraints(minWidth: _BottomBar._item),
      padding: EdgeInsets.only(
        left: selected ? 12 : 0,
        right: selected ? 16 : 0,
      ),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: selected ? palette.tint : Colors.transparent,
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                color: fg,
                size: 22,
              ),
              AnimatedSize(
                duration: _duration,
                curve: _curve,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          destination.label,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: fg,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      child: selected ? pill : Tooltip(message: destination.label, child: pill),
    );
  }
}

class _Rail extends ConsumerWidget {
  const _Rail({
    required this.currentIndex,
    required this.onSelected,
    required this.destinations,
    required this.extended,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;
  final List<AppDestination> destinations;
  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leading = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: extended
          ? GradientExtendedFab(
              tooltip: 'Add a transaction',
              onPressed: () => openQuickAdd(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add'),
            )
          : GradientFab(
              tooltip: 'Add a transaction',
              onPressed: () => openQuickAdd(context),
            ),
    );

    return NavigationRail(
      selectedIndex: currentIndex,
      onDestinationSelected: onSelected,
      extended: extended,
      labelType: extended ? null : NavigationRailLabelType.all,
      leading: leading,
      // NavigationRail scrolls its own body, so the footer trails the
      // destinations rather than pinning to the very bottom — fine at every
      // supported tablet height.
      trailing: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: _RailFooter(extended: extended),
      ),
      destinations: [
        for (final d in destinations)
          NavigationRailDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: Text(d.label),
          ),
      ],
    );
  }
}

/// Workspace switcher + Settings, pinned below the rail's destinations (M1
/// audit §15 — "the workspace switcher and profile move to a rail footer").
class _RailFooter extends ConsumerWidget {
  const _RailFooter({required this.extended});

  final bool extended;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membership = ref.watch(currentMembershipProvider);
    final usableCount =
        (ref.watch(membershipsProvider).value ?? const <Membership>[])
            .where((m) => m.isUsable)
            .length;
    final canSwitch = usableCount > 1;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md, top: AppSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(
            height: 1,
            indent: AppSpacing.md,
            endIndent: AppSpacing.md,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (extended && membership != null)
            _WorkspaceChip(
              name: membership.name,
              onTap: canSwitch ? () => showWorkspaceSwitcher(context) : null,
            )
          else
            IconButton(
              tooltip: canSwitch
                  ? 'Switch workspace'
                  : (membership?.name ?? 'Workspace'),
              onPressed: canSwitch
                  ? () => showWorkspaceSwitcher(context)
                  : null,
              icon: const Icon(Icons.workspaces_outline),
            ),
          const SizedBox(height: AppSpacing.xs),
          if (extended)
            TextButton.icon(
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
              label: const Text('Settings'),
            )
          else
            IconButton(
              tooltip: 'Settings',
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
            ),
        ],
      ),
    );
  }
}

class _WorkspaceChip extends StatelessWidget {
  const _WorkspaceChip({required this.name, this.onTap});

  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 150,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: scheme.secondaryContainer,
                child: Text(
                  name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.unfold_more,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
