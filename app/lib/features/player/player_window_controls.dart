import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// The window buttons the player's top bar draws in place of the title bar.
///
/// The player is a route on top of the app's own title bar, so minimise,
/// maximise and close have to live here or nowhere. The middle button reflects
/// the window's state: a maximised window offers Restore.
class PlayerWindowControls extends StatelessWidget {
  const PlayerWindowControls({
    super.key,
    required this.maximized,
    required this.onToggleMaximize,
    required this.onMinimize,
    required this.onClose,
  });

  /// Whether the window is maximised, which turns the middle button into
  /// Restore.
  final bool maximized;

  final VoidCallback onToggleMaximize;
  final VoidCallback onMinimize;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WindowButton(
          icon: maximized ? Icons.fullscreen_exit : Icons.fullscreen,
          tooltip: maximized ? 'Restore' : 'Maximise',
          onTap: onToggleMaximize,
        ),
        _WindowButton(
          icon: Icons.remove,
          tooltip: 'Minimise',
          onTap: onMinimize,
        ),
        _WindowButton(
          icon: Icons.close,
          tooltip: 'Close',
          hoverColor: AppColors.red,
          onTap: onClose,
        ),
      ],
    );
  }
}

/// A window button in the player's top bar: flat, filling the bar's height the
/// way the title bar's own buttons do, so it reads as a window control rather
/// than as another playback control.
class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.hoverColor,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final Color? hoverColor;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 40,
            height: 34,
            alignment: Alignment.center,
            color: _hovered
                ? (widget.hoverColor ?? Colors.white).withValues(alpha: 0.18)
                : Colors.transparent,
            child: Icon(widget.icon, size: 15, color: Colors.white),
          ),
        ),
      ),
    );
  }
}
