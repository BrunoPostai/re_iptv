import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// The round-ended button of the shelves layout: white for the one thing a page
/// is for, a raised surface for everything beside it.
class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.height = 46,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fill = primary ? Colors.white : palette.surfaceRaised;
    final ink = primary ? palette.ground : Colors.white;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 15,
        fontWeight: primary ? FontWeight.w800 : FontWeight.w700,
      ),
    );
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: ink,
        disabledBackgroundColor: fill.withValues(alpha: 0.35),
        disabledForegroundColor: ink.withValues(alpha: 0.6),
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        visualDensity: VisualDensity.standard,
        shape: const StadiumBorder(),
      ),
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 6),
                Flexible(child: text),
              ],
            ),
    );
  }
}
