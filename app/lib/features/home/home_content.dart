import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/smart_image.dart';

/// The phone home: one continue-watching hero, then horizontal shelves.
class HomeContent extends StatelessWidget {
  const HomeContent({
    super.key,
    required this.progress,
    required this.movies,
    required this.series,
    required this.onProgress,
    required this.onMovie,
    required this.onSeries,
  });

  final List<WatchProgress> progress;
  final List<Movie> movies;
  final List<Series> series;
  final ValueChanged<WatchProgress> onProgress;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;

  @override
  Widget build(BuildContext context) {
    final heroProgress = progress.isNotEmpty ? progress.first : null;
    final heroMovie = heroProgress == null && movies.isNotEmpty ? movies.first : null;
    final heroSeries =
        heroProgress == null && heroMovie == null && series.isNotEmpty ? series.first : null;

    if (heroProgress == null && heroMovie == null && heroSeries == null) {
      return const EmptyBlock(
        message: 'No content yet. Add a playlist or wait for it to sync.',
        icon: Icons.movie_outlined,
      );
    }

    final restProgress = progress.skip(heroProgress == null ? 0 : 1).toList();
    final restMovies = movies.skip(heroMovie == null ? 0 : 1).toList();
    final restSeries = series.skip(heroSeries == null ? 0 : 1).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _Hero(
          progress: heroProgress,
          movie: heroMovie,
          series: heroSeries,
          onTap: () {
            if (heroProgress != null) {
              onProgress(heroProgress);
            } else if (heroMovie != null) {
              onMovie(heroMovie);
            } else if (heroSeries != null) {
              onSeries(heroSeries);
            }
          },
        ),
        if (restProgress.isNotEmpty)
          _Shelf(
            title: 'Continue watching',
            children: [
              for (final item in restProgress)
                _ProgressCard(item: item, onTap: () => onProgress(item)),
            ],
          ),
        if (restMovies.isNotEmpty)
          _Shelf(
            title: 'Movies',
            children: [
              for (final movie in restMovies.take(10))
                _PosterCard(
                  title: movie.name,
                  image: movie.icon,
                  onTap: () => onMovie(movie),
                ),
            ],
          ),
        if (restSeries.isNotEmpty)
          _Shelf(
            title: 'Series',
            children: [
              for (final item in restSeries.take(10))
                _PosterCard(
                  title: item.name,
                  image: item.cover,
                  onTap: () => onSeries(item),
                ),
            ],
          ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.progress,
    required this.movie,
    required this.series,
    required this.onTap,
  });

  final WatchProgress? progress;
  final Movie? movie;
  final Series? series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = progress?.title ?? movie?.name ?? series?.name ?? '';
    final image = progress?.image ?? movie?.icon ?? series?.cover ?? '';
    final percent = progress == null ? null : (progress!.percent * 100).round();

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: 190,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              SmartImage(path: image, fallbackText: title, borderRadius: 8),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.transparent, Color(0xF204080F)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          progress == null ? 'Watch' : 'Continue',
                          style: TextStyle(
                            color: palette.accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (percent != null) ...[
                          const Spacer(),
                          Text(
                            '$percent%',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (percent != null) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: progress!.percent,
                        minHeight: 4,
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation(palette.accent),
                      ),
                    ],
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

class _Shelf extends StatelessWidget {
  const _Shelf({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 10),
          child: Text(
            title,
            style: TextStyle(
              color: palette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
        SizedBox(
          height: 172,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: children.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, index) => children[index],
          ),
        ),
      ],
    );
  }
}

class _PosterCard extends StatelessWidget {
  const _PosterCard({required this.title, required this.image, required this.onTap});

  final String title;
  final String image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 138,
              width: 96,
              child: SmartImage(path: image, fallbackText: title, borderRadius: 6),
            ),
            const SizedBox(height: 5),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 11, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.item, required this.onTap});

  final WatchProgress item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 138,
              width: 96,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SmartImage(path: item.image, fallbackText: item.title, borderRadius: 6),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: item.percent,
                      minHeight: 3,
                      backgroundColor: Colors.white24,
                      valueColor: AlwaysStoppedAnimation(palette.accent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 11, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}
