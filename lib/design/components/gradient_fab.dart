import 'package:flutter/material.dart';

import '../tokens/app_palette.dart';
import '../tokens/app_shadows.dart';

/// FinRoot Soft's "+": a lime circle with a forest icon and the lime glow
/// (`shadow-fab`). The app shell floats one beside the bottom toolbar; it is
/// the app's single quick-add action. (The name predates FinRoot Soft.)
class GradientFab extends StatelessWidget {
  const GradientFab({
    super.key,
    required this.onPressed,
    required this.tooltip,
    this.icon = Icons.add_rounded,
    this.size = defaultSize,
  });

  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;
  final double size;

  static const double defaultSize = 56;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: tooltip,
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
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: size * 0.46, color: palette.onLime),
            ),
          ),
        ),
      ),
    );
  }
}

/// A screen's own floating action ("+ Tracker", "+ Goal"): the lime add
/// pill with forest text and the lime glow, as FinRoot Soft draws every add.
///
/// Drop-in for `FloatingActionButton.extended` — same `icon`, `label` and
/// `onPressed` — so a screen's add button follows the design system.
class GradientExtendedFab extends StatelessWidget {
  const GradientExtendedFab({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.tooltip,
  });

  final VoidCallback onPressed;
  final Widget icon;
  final Widget label;
  final String? tooltip;

  static const double height = 48;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final button = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height / 2),
        color: palette.lime,
        boxShadow: AppShadows.fab,
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: IconTheme.merge(
                data: IconThemeData(color: palette.onLime, size: 20),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: palette.onLime,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [icon, const SizedBox(width: 8), label],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
