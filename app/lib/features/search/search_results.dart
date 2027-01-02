import 'package:flutter/material.dart';

import '../../core/platform/window_class.dart';
import '../../data/models/models.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/shelf.dart';
import '../live/guide_loader.dart';

/// What was found, a shelf for each kind.
class SearchResults extends StatelessWidget {
  const SearchResults({
    super.key,
    required this.channels,
    required this.movies,
    required this.series,
    required this.onChannel,
    required this.onMovie,
    required this.onSeries,
    this.guide,
    this.isHidden,
  });

  final List<Channel> channels;
  final List<Movie> movies;
  final List<Series> series;
  final ValueChanged<Channel> onChannel;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;
  final GuideLoader? guide;
  final bool Function(String categoryId)? isHidden;

  @override
  Widget build(BuildContext context) {
    if (channels.isEmpty && movies.isEmpty && series.isEmpty) {
      return const EmptyBlock(
        message: 'No matching channels, movies or series.',
        icon: Icons.search_off,
      );
    }

    final compact = WindowClass.of(context).isCompact;
    final poster = PosterCard.widthIn(context);
    Widget shelf(String title, int count, double width, double height, IndexedWidgetBuilder card) =>
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Shelf(
            title: '$title, $count found',
            inset: pageInset(context),
            gap: compact ? 12 : 14,
            height: height,
            itemCount: count,
            itemBuilder: (context, index) =>
                SizedBox(width: width, child: card(context, index)),
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (channels.isNotEmpty)
          shelf(
            'Live TV',
            channels.length,
            compact ? 208 : 232,
            ChannelCard.heightOf(context),
            (_, index) => ChannelCard(
              key: ValueKey(channels[index].streamId),
              channel: channels[index],
              guide: guide,
              locked: isHidden?.call(channels[index].categoryId) ?? false,
              onTap: () => onChannel(channels[index]),
            ),
          ),
        if (movies.isNotEmpty)
          shelf(
            'Movies',
            movies.length,
            poster,
            PosterCard.heightFor(context, poster),
            (_, index) => PosterCard(
              title: movies[index].name,
              image: movies[index].icon,
              detail: PosterCard.detailOf(
                movies[index].releaseDate,
                movies[index].rating5Based,
              ),
              onTap: () => onMovie(movies[index]),
            ),
          ),
        if (series.isNotEmpty)
          shelf(
            'Series',
            series.length,
            poster,
            PosterCard.heightFor(context, poster),
            (_, index) => PosterCard(
              title: series[index].name,
              image: series[index].cover,
              detail: PosterCard.detailOf(
                series[index].releaseDate,
                series[index].rating5Based,
              ),
              onTap: () => onSeries(series[index]),
            ),
          ),
      ],
    );
  }
}
