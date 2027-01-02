import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../blocs/settings_bloc.dart';
import '../../core/utils/formatters.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/category_chips.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/hero_panel.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/smart_image.dart';
import '../../widgets/title_bar.dart';
import '../home/home_picks.dart';
import '../player/player_screen.dart';

/// Series detail: seasons, episode list and resume support.
class SeriesDetailScreen extends StatefulWidget {
  const SeriesDetailScreen({super.key, required this.series});

  final Series series;

  @override
  State<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends State<SeriesDetailScreen> {
  SeriesInfo? _info;
  bool _loading = true;
  bool _favorite = false;
  int? _season;
  final Map<String, WatchProgress> _progress = {};

  /// Every episode of the series, in order, each carrying the whole list as its
  /// siblings — what lets the player step to the next episode without coming
  /// back through this page.
  List<MediaItem> _queue = const [];

  Playlist? get _playlist => getIt<PlaylistRepository>().active;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final playlist = _playlist;
    if (playlist == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    // Resume positions are read from the local store while the provider's
    // metadata is still on its way, rather than after it: the episodes list
    // waits for the metadata either way, but the positions must not.
    final watchState = _refreshWatchState();
    final SeriesInfo info;
    try {
      info = await getIt<ContentRepository>().seriesInfo(playlist, widget.series.seriesId);
    } catch (_) {
      // What the catalogue said about the series is still worth showing.
      await watchState;
      if (mounted) setState(() => _loading = false);
      return;
    }
    final queue = _buildQueue(info, playlist);
    await watchState;
    if (!mounted) return;
    setState(() {
      _info = info;
      _queue = queue;
      _season = info.seasons.isEmpty ? null : info.seasons.first;
      _loading = false;
    });
  }

  /// One playable episode.
  MediaItem _mediaItem(
    Series series,
    Episode episode,
    Playlist playlist, {
    List<MediaItem> siblings = const [],
  }) {
    return MediaItem(
      title: series.name,
      subtitle: episode.title.isEmpty
          ? 'S${episode.season} · E${episode.episodeNum}'
          : 'S${episode.season} · E${episode.episodeNum} · ${episode.title}',
      image: episode.image.isNotEmpty ? episode.image : series.cover,
      url: getIt<PlaylistRepository>().sourceFor(playlist).episodeUrl(episode),
      streamId: episode.streamId,
      kind: 'episode',
      parentId: series.seriesId,
      season: episode.season,
      episodeNum: episode.episodeNum,
      containerExtension: episode.containerExtension,
      siblings: siblings,
    );
  }

  /// The series' episodes in season then episode order.
  ///
  /// Sorted rather than left as the panel sent them: `Next` has to mean the
  /// episode after this one, and a panel that lists `1, 10, 2` would otherwise
  /// put episode 10 next.
  List<MediaItem> _buildQueue(SeriesInfo info, Playlist playlist) {
    final items = <MediaItem>[];
    for (final season in ([...info.seasons]..sort())) {
      final episodes = [...?info.episodes[season]]
        ..sort((a, b) => a.episodeNum.compareTo(b.episodeNum));
      for (final episode in episodes) {
        items.add(_mediaItem(info.series, episode, playlist));
      }
    }
    return [for (final item in items) _withSiblings(item, items)];
  }

  /// [item] with the queue attached: the queue cannot contain itself as it is
  /// built, so each item is copied once the list is complete.
  static MediaItem _withSiblings(MediaItem item, List<MediaItem> siblings) => MediaItem(
        title: item.title,
        url: item.url,
        subtitle: item.subtitle,
        image: item.image,
        isLive: item.isLive,
        streamId: item.streamId,
        kind: item.kind,
        parentId: item.parentId,
        season: item.season,
        episodeNum: item.episodeNum,
        containerExtension: item.containerExtension,
        siblings: siblings,
      );

  /// Reads this series' favourite flag and its episodes' resume positions from
  /// the local store.
  ///
  /// Called on load and again as the player pops, which is safe precisely
  /// because it touches no network.
  Future<void> _refreshWatchState() async {
    final playlist = _playlist;
    if (playlist == null) return;
    final content = getIt<ContentRepository>();
    final favorite =
        await content.isFavorite(playlist, ContentKind.series, widget.series.seriesId);
    final progress = await content.continueWatching(playlist, ContentKind.series);
    if (!mounted) return;
    setState(() {
      _favorite = favorite;
      _progress
        ..clear()
        ..addEntries(progress.map((p) => MapEntry(p.id, p)));
    });
  }

  Future<void> _toggleFavorite() async {
    final playlist = _playlist;
    if (playlist == null) return;
    final added = await getIt<ContentRepository>()
        .toggleFavorite(playlist, ContentKind.series, widget.series.seriesId);
    if (mounted) setState(() => _favorite = added);
  }

  Future<void> _play(Episode episode, Series series) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final index = _queue.indexWhere(
      (item) => item.season == episode.season && item.episodeNum == episode.episodeNum,
    );
    // The queue is built from this series' episodes, so only an episode the
    // panel sent twice, or not at all, misses it; that one plays on its own.
    final item = index >= 0
        ? _queue[index]
        : _mediaItem(series, episode, playlist);
    if (item.url.isEmpty) return;
    // The series as it was listed: the provider's details leave the category out.
    if (!await unlockCategory(context, widget.series.categoryId) || !mounted) return;
    final id = ContentRepository.episodeProgressId(series.seriesId, episode.streamId);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: item,
          startAt: _progress[id]?.position ?? Duration.zero,
        ),
      ),
    );
    if (mounted && context.mounted) {
      // Only the watch state: the episode list has not changed, and asking for
      // it again would leave the resume positions behind a provider call that
      // can be slow right after a stream has closed.
      await _refreshWatchState();
    }
  }

  Future<void> _openTrailer(String trailer) async {
    if (trailer.isEmpty) return;
    final uri = Uri.parse('https://www.youtube.com/watch?v=$trailer');
    if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// The episode to carry on with: the one watched last, while it is unfinished.
  (Episode, WatchProgress)? _latest(SeriesInfo? info, int seriesId) {
    (Episode, WatchProgress)? latest;
    for (final episode in info?.episodes.values.expand((list) => list) ?? const <Episode>[]) {
      final progress =
          _progress[ContentRepository.episodeProgressId(seriesId, episode.streamId)];
      if (progress == null) continue;
      if (latest == null || progress.updatedAt.isAfter(latest.$2.updatedAt)) {
        latest = (episode, progress);
      }
    }
    return latest;
  }

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final theme = context.watch<SettingsBloc>().state.theme;
    return Scaffold(
      body: AppBackground(
        image: theme.background,
        child: Column(
          children: [
            AppTitleBar(
              title: config.branding.windowTitle,
              logo: theme.logoSmallFor(config.branding),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: _loading
                  ? const LoadingBlock(message: 'Loading episodes...')
                  : _page(context),
            ),
          ],
        ),
      ),
    );
  }

  /// The picture with what to press, the seasons, and the chosen one's episodes.
  Widget _page(BuildContext context) {
    final compact = WindowClass.of(context).isCompact;
    final inset = pageInset(context);
    final info = _info;
    final series = info?.series ?? widget.series;
    final seasons = info?.seasons ?? const <int>[];
    final episodes = info?.episodes[_season] ?? const <Episode>[];
    final latest = _latest(info, series.seriesId);
    final next = latest?.$1 ?? episodes.firstOrNull;
    final height = compact ? 50.0 : 46.0;
    final trailer = series.youtubeTrailer.isEmpty
        ? null
        : PillButton(
            label: 'Watch trailer',
            height: height,
            onPressed: () => _openTrailer(series.youtubeTrailer),
          );

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: HeroPanel(
            compact: compact,
            title: series.name,
            image: series.cover,
            backdrop: firstBackdrop(series.backdropPath),
            details: [
              FactLine([
                ?yearOf(series.releaseDate),
                if (seasons.length > 1) '${seasons.length} seasons',
                if (series.rating5Based > 0) 'rated ${series.rating5Based.toStringAsFixed(1)}',
              ]),
              if (series.genre.isNotEmpty) FactLine([series.genre], quiet: true),
              if (latest case (_, final progress)) HeroProgress(progress: progress),
            ],
            actions: [
              PillButton(
                primary: true,
                height: height,
                icon: Icons.play_arrow_rounded,
                label: latest == null
                    ? 'Play first episode'
                    : 'Resume S${latest.$1.season} E${latest.$1.episodeNum}',
                onPressed: next == null ? null : () => _play(next, series),
              ),
              if (!compact) ?trailer,
              FavouriteButton(on: _favorite, size: height, onPressed: _toggleFavorite),
            ],
          ),
        ),
        if (series.plot.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
            sliver: SliverToBoxAdapter(
              child: Align(alignment: Alignment.centerLeft, child: PlotText(series.plot)),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, 24, inset, 12),
          sliver: const SliverToBoxAdapter(child: SectionTitle('Episodes')),
        ),
        if (seasons.length > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  itemCount: seasons.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, index) => PillChip(
                    label: 'Season ${seasons[index]}',
                    selected: seasons[index] == _season,
                    onTap: () => setState(() => _season = seasons[index]),
                  ),
                ),
              ),
            ),
          ),
        if (episodes.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 26),
              child: EmptyBlock(
                message: 'No episodes found for this season.',
                icon: Icons.video_library_outlined,
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverList.separated(
              itemCount: episodes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, index) {
                final episode = episodes[index];
                return _EpisodeTile(
                  episode: episode,
                  compact: compact,
                  progress: _progress[
                      ContentRepository.episodeProgressId(series.seriesId, episode.streamId)],
                  onTap: () => _play(episode, series),
                );
              },
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, 20, inset, 28),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (series.cast.isNotEmpty) InfoRow(label: 'Cast', value: series.cast),
                if (compact && trailer != null) ...[const SizedBox(height: 10), trailer],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.episode,
    required this.compact,
    required this.onTap,
    this.progress,
  });

  final Episode episode;
  final bool compact;
  final VoidCallback onTap;
  final WatchProgress? progress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final progress = this.progress;
    final name = episode.title.isEmpty ? 'Episode ${episode.episodeNum}' : episode.title;
    return Semantics(
      button: true,
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: palette.surfaceRaised,
          child: Row(
            children: [
              SizedBox(
                width: compact ? 128 : 160,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: SmartImage(
                    path: episode.image,
                    fallbackText: '${episode.episodeNum}',
                    borderRadius: 0,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${episode.episodeNum}. $name',
                        maxLines: compact ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!compact && episode.plot.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            episode.plot,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: palette.muted, fontSize: 14),
                          ),
                        ),
                      if (compact && episode.duration.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            formatLength(episode.duration),
                            style: TextStyle(color: palette.muted, fontSize: 13),
                          ),
                        ),
                      if (progress != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: ProgressLine(value: progress.percent),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!compact && episode.duration.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: Text(
                    formatLength(episode.duration),
                    style: TextStyle(color: palette.muted, fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
