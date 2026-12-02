import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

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
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        const Text(
          'Search live channels, movies and series.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
        ),
        if (recent.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 8),
            child: Text(
              'RECENT',
              style: TextStyle(
                color: palette.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in recent)
                GestureDetector(
                  onTap: () => onRecent(query),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.25),
                      border: Border.all(color: AppColors.divider),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      query,
                      style: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 4),
          child: Text(
            'BROWSE',
            style: TextStyle(
              color: palette.accent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ),
        _row(Icons.live_tv_outlined, 'Live channels', '$channelCount channels', onChannels),
        _row(Icons.movie_outlined, 'Movies', '$movieCount films', onMovies),
        _row(Icons.video_library_outlined, 'Series', '$seriesCount shows', onSeries),
      ],
    );
  }

  Widget _row(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.divider),
              ),
              child: Icon(icon, size: 20, color: AppColors.textMuted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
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
