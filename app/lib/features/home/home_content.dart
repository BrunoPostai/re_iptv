import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/shelf.dart';
import '../../widgets/smart_image.dart';
import '../live/guide_loader.dart';
import 'home_picks.dart';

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
    final poster = compact ? const Size(112, 168) : const Size(124, 186);

    Widget posters(String title, int count, _Poster Function(int) card) => Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Shelf(
            title: title,
            inset: inset,
            gap: compact ? 12 : 14,
            height: poster.height + textRoom(context, 42),
            itemCount: count,
            itemBuilder: (_, index) => SizedBox(width: poster.width, child: card(index)),
          ),
        );

    return ListView(
      padding: EdgeInsets.only(bottom: compact ? 24 : 16),
      children: [
        if (hasHero)
          _Hero(
            compact: compact,
            topInset: topInset,
            title: heroProgress?.title ?? heroMovie?.name ?? heroSeries!.name,
            image: heroProgress?.image ?? heroMovie?.icon ?? heroSeries!.cover,
            backdrop: backdrop,
            plot: plot,
            progress: heroProgress,
            onPlay: onPlay,
            onOpen: () {
              if (heroProgress != null) {
                onProgress(heroProgress);
              } else if (heroMovie != null) {
                onMovie(heroMovie);
              } else {
                onSeries(heroSeries!);
              }
            },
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
            (i) => _Poster(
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
            (i) => _Poster(
              title: restMovies[i].name,
              image: restMovies[i].icon,
              onTap: () => onMovie(restMovies[i]),
            ),
          ),
        if (restSeries.isNotEmpty)
          posters(
            seriesAreNew ? 'New in series' : 'Series',
            restSeries.length,
            (i) => _Poster(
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
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.compact,
    required this.topInset,
    required this.title,
    required this.image,
    required this.backdrop,
    required this.plot,
    required this.progress,
    required this.onPlay,
    required this.onOpen,
  });

  final bool compact;
  final double topInset;
  final String title;
  final String image;
  final String backdrop;
  final String plot;
  final WatchProgress? progress;
  final void Function({required bool resume})? onPlay;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => compact ? _phone(context) : _window(context);

  /// Lets [child] run out into the page instead of ending at an edge. A fade to
  /// a colour would show against a theme that has a picture behind it.
  static Widget _fade(Widget child, {required List<double> stops}) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.white, Colors.white, Colors.transparent],
          stops: stops,
        ).createShader(bounds),
        child: child,
      );

  Widget _phone(BuildContext context) {
    final palette = context.palette;
    final wide = backdrop.isNotEmpty;
    return SizedBox(
      height: 420,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: _fade(
              SmartImage(path: wide ? backdrop : image, fallbackText: title, borderRadius: 0),
              stops: const [0, 0.35, 0.97],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, palette.ground.withValues(alpha: 0.85)],
                stops: const [0.3, 0.75],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._words(context, size: 40),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _main(height: 50)),
                    if (onPlay != null) ...[
                      const SizedBox(width: 10),
                      PillButton(label: 'Details', height: 50, onPressed: onOpen),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _window(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: textRoom(context, 312) + topInset,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(child: _fade(_scenery(), stops: const [0, 0.6, 1])),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  palette.ground.withValues(alpha: 0.94),
                  palette.ground.withValues(alpha: 0.7),
                  palette.ground.withValues(alpha: 0),
                ],
                stops: const [0, 0.36, 0.66],
              ),
            ),
          ),
          // The poster itself, whole, where there is no wide picture to look at.
          if (backdrop.isEmpty && image.isNotEmpty)
            Positioned(
              right: 72,
              top: topInset + 10,
              bottom: 18,
              child: ExcludeSemantics(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: SmartImage(path: image, fallbackText: title, borderRadius: 10),
                ),
              ),
            ),
          Positioned(
            left: 36,
            top: topInset,
            bottom: 8,
            width: 520,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A long title is given the room a short one leaves empty.
                ..._words(context, size: title.length > 22 ? 40 : 60),
                const SizedBox(height: 18),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: _main(height: 46)),
                    if (onPlay != null) ...[
                      if (progress != null) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: PillButton(
                            label: 'From the start',
                            onPressed: () => onPlay!(resume: false),
                          ),
                        ),
                      ],
                      const SizedBox(width: 10),
                      Flexible(child: PillButton(label: 'Details', onPressed: onOpen)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The provider's wide picture, or the poster blurred into a wash of its
  /// colours: stretched over the width it would be a strip out of its middle.
  Widget _scenery() {
    if (backdrop.isNotEmpty) {
      return SmartImage(path: backdrop, fallbackText: title, borderRadius: 0);
    }
    if (image.isEmpty) return const SizedBox.shrink();
    return ClipRect(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
        child: SmartImage(path: image, fallbackText: title, borderRadius: 0),
      ),
    );
  }

  Widget _main({required double height}) {
    final play = onPlay;
    return PillButton(
      primary: true,
      height: height,
      icon: play == null ? null : Icons.play_arrow_rounded,
      label: play == null
          ? (progress == null ? 'See details' : 'Go to episodes')
          : (progress == null ? 'Watch' : 'Resume'),
      onPressed: play == null ? onOpen : () => play(resume: true),
    );
  }

  List<Widget> _words(BuildContext context, {required double size}) {
    final progress = this.progress;
    return [
      if (progress != null) ...[
        const Text(
          'Where you left off',
          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
      ],
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: size,
          height: 1,
          letterSpacing: -size * 0.02,
          fontWeight: FontWeight.w900,
        ),
      ),
      if (!compact && plot.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          plot,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFFE6DEEC),
            fontSize: 15,
            height: 1.45,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
      if (progress != null) ...[
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Row(
            children: [
              Expanded(child: ProgressLine(value: progress.percent, height: 5)),
              const SizedBox(width: 12),
              Text(
                timeLeft(progress),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }
}

class _Poster extends StatelessWidget {
  const _Poster({
    required this.title,
    required this.image,
    required this.onTap,
    this.progress,
  });

  final String title;
  final String image;
  final VoidCallback onTap;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    SmartImage(path: image, fallbackText: title, borderRadius: 8),
                    if (progress != null)
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: ProgressLine(value: progress!),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: textRoom(context, 42),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
