import 'package:flutter/material.dart';

import '../../core/platform/window_class.dart';
import '../../data/models/models.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/hero_panel.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/shelf.dart';
import '../live/guide_loader.dart';

/// Home: one thing to carry on with, then shelves of channels, films and series.
///
/// The same page on both shapes. A phone stacks the picture over the words; a
/// window has the width to put them side by side.
class HomeContent extends StatelessWidget {
  const HomeContent({
    super.key,
    required this.progress,
    required this.movies,
    required this.series,
    required this.onProgress,
    required this.onMovie,
    required this.onSeries,
    this.channels = const [],
    this.ownChannels = false,
    this.guide,
    this.onChannel,
    this.onPlay,
    this.backdrop = '',
    this.plot = '',
    this.moviesAreNew = false,
    this.seriesAreNew = false,
    this.topInset = 0,
    this.footer,
  });

  final List<WatchProgress> progress;
  final List<Movie> movies;
  final List<Series> series;
  final ValueChanged<WatchProgress> onProgress;
  final ValueChanged<Movie> onMovie;
  final ValueChanged<Series> onSeries;

  final List<Channel> channels;

  /// Whether [channels] are the viewer's: favourites, or ones they watched.
  final bool ownChannels;
  final GuideLoader? guide;
  final ValueChanged<Channel>? onChannel;

  /// Plays the hero film straight away, from where it was left or from the
  /// start. Null when the hero can only be opened, as a series can.
  final void Function({required bool resume})? onPlay;

  /// A wide picture and a line about the hero, when the provider has them.
  final String backdrop;
  final String plot;

  final bool moviesAreNew;
  final bool seriesAreNew;

  /// Room kept clear above the hero's words for the window buttons drawn on it.
  final double topInset;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final compact = WindowClass.of(context).isCompact;
    final heroProgress = progress.isNotEmpty ? progress.first : null;
    final heroMovie = heroProgress == null && movies.isNotEmpty ? movies.first : null;
    final heroSeries =
        heroProgress == null && heroMovie == null && series.isNotEmpty ? series.first : null;
    final hasHero = heroProgress != null || heroMovie != null || heroSeries != null;

    if (!hasHero && channels.isEmpty) {
      return const EmptyBlock(
        message: 'No content yet. Add a playlist or wait for it to sync.',
        icon: Icons.movie_outlined,
      );
    }

    final restProgress = progress.skip(heroProgress == null ? 0 : 1).take(20).toList();
    final restMovies = movies.skip(heroMovie == null ? 0 : 1).take(20).toList();
    final restSeries = series.skip(heroSeries == null ? 0 : 1).take(20).toList();
    final inset = compact ? 16.0 : 36.0;
    final poster = PosterCard.widthIn(context);

    Widget posters(String title, int count, PosterCard Function(int) card) => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Shelf(
            title: title,
            inset: inset,
            gap: compact ? 12 : 14,
            height: PosterCard.heightFor(context, poster),
            itemCount: count,
            itemBuilder: (_, index) => SizedBox(width: poster, child: card(index)),
          ),
        );

    return ListView(
      padding: EdgeInsets.only(bottom: compact ? 24 : 16),
      children: [
        if (hasHero)
          HeroPanel(
            compact: compact,
            topInset: topInset,
            lead: heroProgress == null ? null : 'Where you left off',
            title: heroProgress?.title ?? heroMovie?.name ?? heroSeries!.name,
            image: heroProgress?.image ?? heroMovie?.icon ?? heroSeries!.cover,
            backdrop: backdrop,
            details: [
              if (!compact && plot.isNotEmpty) HeroPlot(plot),
              if (heroProgress != null) HeroProgress(progress: heroProgress),
            ],
            actions: _heroActions(
              compact: compact,
              started: heroProgress != null,
              onOpen: () {
                if (heroProgress != null) {
                  onProgress(heroProgress);
                } else if (heroMovie != null) {
                  onMovie(heroMovie);
                } else {
                  onSeries(heroSeries!);
                }
              },
            ),
          )
        else
          SizedBox(height: topInset),
        if (channels.isNotEmpty && guide != null)
          Padding(
            padding: EdgeInsets.only(top: hasHero ? 12 : 20),
            child: Shelf(
              title: ownChannels ? 'Your channels, live' : 'Live TV',
              inset: inset,
              gap: compact ? 12 : 14,
              height: ChannelCard.heightOf(context),
              itemCount: channels.length,
              itemBuilder: (_, index) => SizedBox(
                width: compact ? 208 : 232,
                child: ChannelCard(
                  channel: channels[index],
                  guide: guide!,
                  onTap: () => onChannel?.call(channels[index]),
                ),
              ),
            ),
          ),
        if (restProgress.isNotEmpty)
          posters(
            'Continue watching',
            restProgress.length,
            (i) => PosterCard(
              title: restProgress[i].title,
              image: restProgress[i].image,
              progress: restProgress[i].percent,
              onTap: () => onProgress(restProgress[i]),
            ),
          ),
        if (restMovies.isNotEmpty)
          posters(
            moviesAreNew ? 'New in movies' : 'Movies',
            restMovies.length,
            (i) => PosterCard(
              title: restMovies[i].name,
              image: restMovies[i].icon,
              onTap: () => onMovie(restMovies[i]),
            ),
          ),
        if (restSeries.isNotEmpty)
          posters(
            seriesAreNew ? 'New in series' : 'Series',
            restSeries.length,
            (i) => PosterCard(
              title: restSeries[i].name,
              image: restSeries[i].cover,
              onTap: () => onSeries(restSeries[i]),
            ),
          ),
        if (footer != null)
          Padding(padding: EdgeInsets.fromLTRB(inset, 24, inset, 0), child: footer),
      ],
    );
  }

  List<Widget> _heroActions({
    required bool compact,
    required bool started,
    required VoidCallback onOpen,
  }) {
    final height = compact ? 50.0 : 46.0;
    final play = onPlay;
    if (play == null) {
      return [
        PillButton(
          primary: true,
          height: height,
          label: started ? 'Go to episodes' : 'See details',
          onPressed: onOpen,
        ),
      ];
    }
    return [
      PillButton(
        primary: true,
        height: height,
        icon: Icons.play_arrow_rounded,
        label: started ? 'Resume' : 'Watch',
        onPressed: () => play(resume: true),
      ),
      if (started && !compact)
        PillButton(
          label: 'From the start',
          height: height,
          onPressed: () => play(resume: false),
        ),
      PillButton(label: 'Details', height: height, onPressed: onOpen),
    ];
  }
}
