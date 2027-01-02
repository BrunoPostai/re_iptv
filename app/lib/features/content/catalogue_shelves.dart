import 'package:flutter/material.dart';

import '../../core/platform/window_class.dart';
import '../../data/models/models.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/shelf.dart';

/// A catalogue as shelves: what was started, then one row of posters per category,
/// with "See all" handing the category to the grid.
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
    this.isHidden,
  });

  final ContentKind kind;
  final List<Category> categories;
  final List<Movie> movies;
  final List<Series> series;
  final List<WatchProgress> progress;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;
  final ValueChanged<Category> onSeeAll;

  /// Categories that ask for a PIN are not put on show; they stay on the list of
  /// categories.
  final bool Function(String categoryId)? isHidden;

  /// The most a shelf carries. "See all" has the rest.
  static const _perShelf = 30;

  @override
  Widget build(BuildContext context) => kind == ContentKind.movie
      ? _shelves<Movie>(
          context,
          movies,
          category: (movie) => movie.categoryId,
          startedId: (movie) => '${movie.streamId}',
          progressId: (item) => item.id,
          card: (movie, progress) => PosterCard(
            title: movie.name,
            image: movie.icon,
            progress: progress,
            onTap: () => onMovie(movie),
          ),
        )
      : _shelves<Series>(
          context,
          series,
          category: (item) => item.categoryId,
          startedId: (item) => '${item.seriesId}',
          progressId: (item) => '${item.parentId}',
          card: (item, progress) => PosterCard(
            title: item.name,
            image: item.cover,
            progress: progress,
            onTap: () => onSeries(item),
          ),
        );

  Widget _shelves<T>(
    BuildContext context,
    List<T> items, {
    required String Function(T) category,
    required String Function(T) startedId,
    required String Function(WatchProgress) progressId,
    required PosterCard Function(T, double? progress) card,
  }) {
    final byCategory = <String, List<T>>{};
    final byId = <String, T>{};
    final started = {for (final item in progress.reversed) progressId(item): item.percent};
    for (final item in items) {
      if (isHidden?.call(category(item)) ?? false) continue;
      byCategory.putIfAbsent(category(item), () => []).add(item);
      if (started.containsKey(startedId(item))) byId[startedId(item)] = item;
    }
    // Several started episodes are one series, placed by the latest of them.
    final carryOn = [for (final id in {for (final p in progress) progressId(p)}) ?byId[id]];

    final shelves = <(String, List<T>, VoidCallback?)>[
      if (carryOn.isNotEmpty) ('Continue watching', carryOn, null),
      for (final entry in categories)
        if (byCategory.remove(entry.id) case final filed?)
          (entry.name, filed, () => onSeeAll(entry)),
    ];
    // What the provider files under a category it does not list.
    final rest = [for (final filed in byCategory.values) ...filed];
    if (rest.isNotEmpty) shelves.add(('Other', rest, null));

    if (shelves.isEmpty) {
      return const EmptyBlock(
        message: 'No content in this catalogue yet.',
        icon: Icons.movie_outlined,
      );
    }

    final compact = WindowClass.of(context).isCompact;
    final width = PosterCard.widthIn(context);
    return ListView.builder(
      key: const PageStorageKey('shelves'),
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: shelves.length,
      itemBuilder: (context, index) {
        final (title, filed, seeAll) = shelves[index];
        return Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Shelf(
            key: ValueKey(title),
            title: title,
            inset: pageInset(context),
            gap: compact ? 12 : 14,
            height: PosterCard.heightFor(context, width),
            onSeeAll: seeAll,
            itemCount: seeAll == null ? filed.length : filed.length.clamp(0, _perShelf),
            itemBuilder: (_, i) => SizedBox(
              width: width,
              child: card(
                filed[i],
                // Elsewhere too, so that a started film is known when met again.
                started[startedId(filed[i])],
              ),
            ),
          ),
        );
      },
    );
  }
}
