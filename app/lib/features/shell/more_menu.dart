import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/common.dart';

/// Everything that does not fit in the four bottom tabs.
enum MoreDestination { replay, search, playlists, settings, account }

/// Opens the top-left More menu and returns what was chosen.
Future<MoreDestination?> showMoreMenu(BuildContext context) {
  return showModalBottomSheet<MoreDestination>(
    context: context,
    backgroundColor: context.palette.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: 20, bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: SectionTitle('More'),
            ),
            _MoreRow(MoreDestination.replay, Icons.history, 'Replay'),
            _MoreRow(MoreDestination.search, Icons.search, 'Search'),
            _MoreRow(MoreDestination.playlists, Icons.playlist_play, 'Playlists'),
            _MoreRow(MoreDestination.settings, Icons.settings_outlined, 'Settings'),
            _MoreRow(MoreDestination.account, Icons.account_box_outlined, 'Account'),
          ],
        ),
      ),
    ),
  );
}

class _MoreRow extends StatelessWidget {
  const _MoreRow(this.destination, this.icon, this.label);

  final MoreDestination destination;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => Navigator.of(context).pop(destination),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Icon(icon, size: 24, color: Colors.white),
                const SizedBox(width: 18),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
