import 'package:flutter/material.dart';

import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/category_chips.dart';
import '../../widgets/common.dart';

/// The search screen before a query: recent queries and the three catalogues.
class SearchLanding extends StatelessWidget {
  const SearchLanding({
    super.key,
    required this.recent,
    required this.channelCount,
    required this.movieCount,
    required this.seriesCount,
    required this.onRecent,
    required this.onChannels,
    required this.onMovies,
    required this.onSeries,
  });

  final List<String> recent;
  final int channelCount;
  final int movieCount;
  final int seriesCount;
  final ValueChanged<String> onRecent;
  final VoidCallback onChannels;
  final VoidCallback onMovies;
  final VoidCallback onSeries;

  @override
  Widget build(BuildContext context) {
    final inset = pageInset(context);
    final places = [
      _Place(Icons.live_tv, 'Live channels', '$channelCount channels', onChannels),
      _Place(Icons.movie_outlined, 'Movies', '$movieCount films', onMovies),
      _Place(Icons.video_library_outlined, 'Series', '$seriesCount shows', onSeries),
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(inset, 20, inset, 24),
      children: [
        if (recent.isNotEmpty) ...[
          const SectionTitle('Searched before'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in recent)
                SizedBox(height: 38, child: PillChip(label: query, onTap: () => onRecent(query))),
            ],
          ),
          const SizedBox(height: 28),
        ],
        SectionTitle(recent.isEmpty ? 'Look through' : 'Or look through'),
        const SizedBox(height: 12),
        if (WindowClass.of(context).isCompact)
          for (final place in places)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: place)
        else
          Row(
            children: [
              for (final (index, place) in places.indexed) ...[
                if (index > 0) const SizedBox(width: 14),
                Expanded(child: place),
              ],
            ],
          ),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  const _Place(this.icon, this.title, this.detail, this.onTap);

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: palette.surfaceRaised,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(icon, size: 28, color: Colors.white),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(detail, style: TextStyle(color: palette.muted, fontSize: 14)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
