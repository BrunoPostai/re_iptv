import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/smart_image.dart';

/// Results grouped by kind, in one scroll.
class SearchResults extends StatelessWidget {
  const SearchResults({
    super.key,
    required this.channels,
    required this.movies,
    required this.series,
    required this.onChannel,
    required this.onMovie,
    required this.onSeries,
  });

  final List<Channel> channels;
  final List<Movie> movies;
  final List<Series> series;
  final ValueChanged<Channel> onChannel;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;

  @override
  Widget build(BuildContext context) {
    if (channels.isEmpty && movies.isEmpty && series.isEmpty) {
      return const EmptyBlock(
        message: 'No matching channels, movies or series.',
        icon: Icons.search_off,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        if (channels.isNotEmpty)
          _section(
            context,
            'LIVE',
            channels.length,
            [
              for (final channel in channels)
                _row(
                  title: channel.name,
                  subtitle: 'Channel ${channel.num}',
                  image: channel.icon,
                  square: true,
                  onTap: () => onChannel(channel),
                ),
            ],
          ),
        if (movies.isNotEmpty)
          _section(
            context,
            'MOVIES',
            movies.length,
            [
              for (final movie in movies)
                _row(
                  title: movie.name,
                  subtitle: [
                    if (movie.releaseDate.isNotEmpty) movie.releaseDate,
                    if (movie.rating5Based > 0) '★ ${movie.rating5Based.toStringAsFixed(1)}',
                  ].join(' · '),
                  image: movie.icon,
                  onTap: () => onMovie(movie),
                ),
            ],
          ),
        if (series.isNotEmpty)
          _section(
            context,
            'SERIES',
            series.length,
            [
              for (final item in series)
                _row(
                  title: item.name,
                  subtitle: [
                    if (item.releaseDate.isNotEmpty) item.releaseDate,
                    if (item.rating5Based > 0) '★ ${item.rating5Based.toStringAsFixed(1)}',
                  ].join(' · '),
                  image: item.cover,
                  onTap: () => onSeries(item),
                ),
            ],
          ),
      ],
    );
  }

  Widget _section(
    BuildContext context,
    String label,
    int count,
    List<Widget> rows,
  ) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
            ],
          ),
        ),
        ...rows,
      ],
    );
  }

  Widget _row({
    required String title,
    required String subtitle,
    required String image,
    required VoidCallback onTap,
    bool square = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: square ? 42 : 44,
              height: square ? 42 : 66,
              child: SmartImage(
                path: image,
                fallbackText: title,
                borderRadius: 4,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                      ),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
