import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';

/// The phone catalogue: a continue-watching shelf and one horizontal poster row
/// per category, with "See all" handing the category back to the grid.
class CatalogueShelves extends StatelessWidget {
  const CatalogueShelves({
    super.key,
    required this.kind,
    required this.categories,
    required this.movies,
    required this.series,
    required this.progress,
    required this.onMovie,
    required this.onSeries,
    required this.onSeeAll,
  });

  final ContentKind kind;
  final List<Category> categories;
  final List<Movie> movies;
  final List<Series> series;
  final List<WatchProgress> progress;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;
  final ValueChanged<Category> onSeeAll;

  @override
  Widget build(BuildContext context) {
    final continueCards = _continueCards();
    final shelves = <(Category, List<Widget>)>[];
    for (final category in categories) {
      final cards = <Widget>[
        if (kind == ContentKind.movie)
          for (final movie in movies.where((m) => m.categoryId == category.id))
            _card(
              movie.name,
              movie.icon,
              movie.rating5Based,
              null,
              () => onMovie(movie),
            ),
        if (kind == ContentKind.series)
          for (final item in series.where((s) => s.categoryId == category.id))
            _card(
              item.name,
              item.cover,
              item.rating5Based,
              null,
              () => onSeries(item),
            ),
      ];
      if (cards.isNotEmpty) shelves.add((category, cards));
    }

    if (shelves.isEmpty && continueCards.isEmpty) {
      return const EmptyBlock(
        message: 'No content in this catalogue yet.',
        icon: Icons.movie_outlined,
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        if (continueCards.isNotEmpty)
          _shelf(context, 'Continue watching', continueCards, null),
        // A provider can expose hundreds of categories; the first dozen that
        // actually carry titles are enough for a landing shelf.
        for (final shelf in shelves.take(12))
          _shelf(context, shelf.$1.name, shelf.$2, () => onSeeAll(shelf.$1)),
      ],
    );
  }

  List<Widget> _continueCards() {
    final cards = <Widget>[];
    if (kind == ContentKind.movie) {
      for (final item in progress) {
        for (final movie in movies) {
          if ('${movie.streamId}' == item.id) {
            cards.add(_card(
              movie.name,
              movie.icon,
              movie.rating5Based,
              item.percent,
              () => onMovie(movie),
            ));
            break;
          }
        }
      }
    } else if (kind == ContentKind.series) {
      for (final item in progress) {
        for (final seriesItem in series) {
          if (seriesItem.seriesId == item.parentId) {
            cards.add(_card(
              seriesItem.name,
              seriesItem.cover,
              seriesItem.rating5Based,
              item.percent,
              () => onSeries(seriesItem),
            ));
            break;
          }
        }
      }
    }
    return cards;
  }

  Widget _shelf(
    BuildContext context,
    String title,
    List<Widget> cards,
    VoidCallback? onSeeAll,
  ) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              if (onSeeAll != null)
                TextButton(
                  onPressed: onSeeAll,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    'See all',
                    style: TextStyle(color: palette.accent, fontSize: 11.5),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 182,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: cards.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, index) => SizedBox(width: 104, child: cards[index]),
          ),
        ),
      ],
    );
  }

  Widget _card(
    String title,
    String image,
    double rating,
    double? progress,
    VoidCallback onTap,
  ) {
    return PosterCard(
      title: title,
      image: image,
      rating: rating > 0 ? rating : null,
      progress: progress,
      onTap: onTap,
    );
  }
}
