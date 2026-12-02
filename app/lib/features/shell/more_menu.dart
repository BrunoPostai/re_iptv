import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Everything that does not fit in the four bottom tabs.
enum MoreDestination { replay, search, playlists, settings, account }

/// Opens the top-left More menu and returns what was chosen.
Future<MoreDestination?> showMoreMenu(BuildContext context) {
  final palette = context.palette;

  return showModalBottomSheet<MoreDestination>(
    context: context,
    backgroundColor: palette.panelAlt,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'MORE',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
          _MoreRow(MoreDestination.replay, Icons.history, 'Replay', palette.accent),
          _MoreRow(MoreDestination.search, Icons.search, 'Search', palette.accent),
          _MoreRow(MoreDestination.playlists, Icons.playlist_play, 'Playlists', palette.accent),
          _MoreRow(MoreDestination.settings, Icons.settings_outlined, 'Settings', palette.accent),
          _MoreRow(MoreDestination.account, Icons.account_box_outlined, 'Account', palette.accent),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _MoreRow extends StatelessWidget {
  const _MoreRow(this.destination, this.icon, this.label, this.accent);

  final MoreDestination destination;
  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20, color: accent),
      title: Text(
        label,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
      ),
      onTap: () => Navigator.of(context).pop(destination),
    );
  }
}
