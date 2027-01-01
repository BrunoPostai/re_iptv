import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../blocs/playlist_bloc.dart';
import '../blocs/settings_bloc.dart';
import '../core/config/app_config.dart';
import '../core/di/injector.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../data/models/models.dart';
import '../data/repositories/content_repository.dart';
import '../data/repositories/playlist_repository.dart';
import '../data/sources/playlist_source.dart';
import '../widgets/common.dart';
import '../widgets/pill_button.dart';
import '../widgets/pin_dialog.dart';
import '../widgets/shell_scope.dart';
import '../widgets/title_bar.dart';
import 'home/home_content.dart';
import 'home/home_picks.dart';
import 'live/guide_loader.dart';
import 'movies/movie_detail_screen.dart';
import 'player/player_screen.dart';
import 'series/series_detail_screen.dart';

/// Landing screen: a continue-watching hero and shelves of channels, movies and
/// series. The phone shows it as a tab, the desktop beside its side menu.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onMenu, this.onPlaylists, this.visit = 0});

  /// Opens the shell's More menu. Null when this screen is pushed on its own.
  final VoidCallback? onMenu;

  /// Opens the playlists, for the desktop's line about the current one.
  final VoidCallback? onPlaylists;

  /// Changes each time the viewer comes back here, which is when the lists are
  /// read again.
  final int visit;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _version = '1.0.6';
  bool _loading = true;
  List<WatchProgress> _progress = const [];
  List<Movie> _movies = const [];
  List<Series> _series = const [];
  List<Channel> _channels = const [];
  bool _ownChannels = false;
  bool _newMovies = false;
  bool _newSeries = false;

  /// The whole catalogue, hidden categories included: what is being watched may
  /// be in one, and is looked up here when it is opened.
  List<Movie> _allMovies = const [];
  List<Series> _allSeries = const [];

  /// What the provider says about the film at the top of the page.
  Movie? _heroInfo;
  int? _heroInfoFor;
  GuideLoader? _guide;
  String? _activePlaylistId;
  late final StreamSubscription<String> _updates;

  /// Bumped by every load, so that only the last one started is shown.
  int _loadGeneration = 0;

  Playlist? get _playlist => getIt<PlaylistRepository>().active;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _load();
    _updates = getIt<ContentRepository>().updates.listen((playlistId) {
      if (playlistId == _playlist?.id) _load();
    });
  }

  @override
  void didUpdateWidget(HomeScreen old) {
    super.didUpdateWidget(old);
    if (old.visit != widget.visit) _load();
  }

  @override
  void dispose() {
    _guide?.dispose();
    _updates.cancel();
    super.dispose();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (_) {}
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final playlist = _playlist;
    if (_activePlaylistId != playlist?.id || _guide == null) {
      _guide?.dispose();
      _guide = playlist == null
          ? null
          : GuideLoader((id) => getIt<ContentRepository>().shortEpg(playlist, id));
      _heroInfo = null;
      _heroInfoFor = null;
    }
    _activePlaylistId = playlist?.id;
    if (playlist == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _progress = const [];
          _movies = const [];
          _series = const [];
          _channels = const [];
          _heroInfo = null;
          _heroInfoFor = null;
        });
      }
      return;
    }

    final content = getIt<ContentRepository>();
    final results = await Future.wait([
      content.continueWatching(playlist, ContentKind.movie),
      content.continueWatching(playlist, ContentKind.series),
      content.movies(playlist),
      content.series(playlist),
      content.channels(playlist),
      content.favorites(playlist, ContentKind.live),
      content.watched(playlist, ContentKind.live),
    ]);
    if (!mounted || generation != _loadGeneration) return;

    final progress = <WatchProgress>[
      ...results[0] as List<WatchProgress>,
      ...results[1] as List<WatchProgress>,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    // Hidden categories ask for a PIN to open, so they are not put on show here.
    final isHidden = context.read<SettingsBloc>().state.isHidden;
    final allMovies = results[2] as List<Movie>;
    final allSeries = results[3] as List<Series>;
    final movies = newestFirst(
      [for (final movie in allMovies) if (!isHidden(movie.categoryId)) movie],
      (movie) => movie.added,
    );
    final series = newestFirst(
      [for (final item in allSeries) if (!isHidden(item.categoryId)) item],
      (item) => item.lastModified,
    );
    final channels = homeChannels(
      channels: results[4] as List<Channel>,
      favorites: results[5] as List<String>,
      watched: results[6] as List<String>,
      isHidden: isHidden,
    );

    setState(() {
      _progress = progress;
      _allMovies = allMovies;
      _allSeries = allSeries;
      _movies = movies.items;
      _newMovies = movies.dated;
      _series = series.items;
      _newSeries = series.dated;
      _channels = channels.channels;
      _ownChannels = channels.own;
      _loading = false;
    });
    await _loadHeroInfo(playlist, generation);
  }

  /// The film the hero is about, or null when it is a series.
  Movie? get _heroMovie {
    if (_progress.isEmpty) return _movies.isEmpty ? null : _movies.first;
    final item = _progress.first;
    if (item.kind != 'movie') return null;
    for (final movie in _allMovies) {
      if ('${movie.streamId}' == item.id) return movie;
    }
    return null;
  }

  Series? get _heroSeries {
    if (_progress.isEmpty) return _movies.isEmpty && _series.isNotEmpty ? _series.first : null;
    final item = _progress.first;
    if (item.kind == 'movie') return null;
    for (final series in _allSeries) {
      if (series.seriesId == item.parentId) return series;
    }
    return null;
  }

  /// A film is listed without its plot or wide picture; those take a request of
  /// their own, made for the one film that shows them.
  Future<void> _loadHeroInfo(Playlist playlist, int generation) async {
    final movie = _heroMovie;
    if (movie == null || _heroInfoFor == movie.streamId) return;
    final info = await getIt<ContentRepository>().movieInfo(playlist, movie);
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _heroInfo = info;
      _heroInfoFor = movie.streamId;
    });
  }

  Future<void> _playMovie(Movie movie, {required bool resume}) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final url = getIt<PlaylistRepository>().sourceFor(playlist).movieUrl(movie);
    if (url.isEmpty) return;
    final startAt =
        resume && _progress.isNotEmpty ? _progress.first.position : Duration.zero;
    if (!await unlockCategory(context, movie.categoryId) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: movie.name,
            subtitle: movie.genre,
            image: movie.icon,
            url: url,
            streamId: movie.streamId,
            kind: 'movie',
            parentId: movie.streamId,
            containerExtension: movie.containerExtension,
          ),
          startAt: startAt,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _playChannel(Channel channel) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final url = getIt<PlaylistRepository>().sourceFor(playlist).liveUrl(channel);
    if (url.isEmpty) return;
    if (!await unlockCategory(context, channel.categoryId) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: channel.name,
            subtitle: playlist.name,
            image: channel.icon,
            url: url,
            isLive: true,
            streamId: channel.streamId,
            kind: 'live',
            parentId: channel.streamId,
          ),
        ),
      ),
    );
    if (!mounted) return;
    await getIt<ContentRepository>().markWatched(playlist, ContentKind.live, channel.streamId);
    if (mounted) await _load();
  }

  Future<void> _openMovie(Movie movie) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MovieDetailScreen(movie: movie)),
    );
    if (mounted) await _load();
  }

  Future<void> _openSeries(Series series) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SeriesDetailScreen(series: series)),
    );
    if (mounted) await _load();
  }

  Future<void> _openProgress(WatchProgress item) async {
    if (item.kind == 'movie') {
      for (final movie in _allMovies) {
        if ('${movie.streamId}' == item.id) {
          await _openMovie(movie);
          return;
        }
      }
      return;
    }
    for (final series in _allSeries) {
      if (series.seriesId == item.parentId) {
        await _openSeries(series);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    final inShell = ShellScope.of(context);

    final bar = AppTitleBar(
      title: '${config.branding.windowTitle}  v$_version',
      logo: settings.theme.logoSmallFor(config.branding),
      onMenu: widget.onMenu,
    );
    final content = _loading
        ? const LoadingBlock(message: 'Loading your library...')
        : _content(config, inShell: inShell);

    return Scaffold(
      body: AppBackground(
        image: settings.theme.background,
        child: MultiBlocListener(
          listeners: [
            BlocListener<PlaylistBloc, PlaylistState>(
              listenWhen: (previous, current) => previous.active?.id != current.active?.id,
              listener: (context, state) {
                if (state.active?.id != _activePlaylistId) _load();
              },
            ),
            BlocListener<SettingsBloc, SettingsState>(
              listenWhen: (previous, current) =>
                  previous.hiddenCategories != current.hiddenCategories,
              listener: (_, __) => _load(),
            ),
          ],
          // In a window the hero's picture runs up behind the window buttons.
          child: inShell
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    content,
                    Positioned(top: 0, left: 0, right: 0, child: bar),
                  ],
                )
              : Column(
                  children: [
                    bar,
                    Expanded(child: content),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        config.branding.noSellNotice,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _content(AppConfig config, {required bool inShell}) {
    final features = config.features;
    if (_playlist == null && widget.onPlaylists != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Add a playlist to start watching',
              style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            PillButton(label: 'Add a playlist', primary: true, onPressed: widget.onPlaylists),
          ],
        ),
      );
    }
    final movie = _heroMovie;
    final series = _heroSeries;
    final info = _heroInfoFor == movie?.streamId ? _heroInfo : null;
    return HomeContent(
      progress: _progress,
      movies: features.movies ? _movies : const [],
      series: features.series ? _series : const [],
      channels: features.live ? _channels : const [],
      ownChannels: _ownChannels,
      guide: _guide,
      moviesAreNew: _newMovies,
      seriesAreNew: _newSeries,
      backdrop: firstBackdrop(movie == null
          ? (series?.backdropPath ?? '')
          : (info?.backdropPath ?? movie.backdropPath)),
      plot: movie == null ? (series?.plot ?? '') : (info?.plot ?? movie.plot),
      topInset: inShell ? 38 : 0,
      onPlay: movie == null
          ? null
          : ({required resume}) => _playMovie(movie, resume: resume),
      onChannel: _playChannel,
      onProgress: _openProgress,
      onMovie: _openMovie,
      onSeries: _openSeries,
      footer: inShell
          ? _PlaylistLine(
              version: _version,
              notice: config.branding.noSellNotice,
              onChange: features.changePlaylist ? widget.onPlaylists : null,
            )
          : null,
    );
  }
}

/// Which playlist this is, until when, and the small print under it.
class _PlaylistLine extends StatelessWidget {
  const _PlaylistLine({required this.version, required this.notice, this.onChange});

  final String version;
  final String notice;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlaylistBloc>().state;
    final expiry = state.auth?.expiryDateTime;
    final style = TextStyle(
      color: context.palette.muted,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                '${state.active?.name ?? ''}, expires: '
                '${expiry == null ? '—' : formatDate(expiry)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: Colors.white),
              ),
            ),
            if (onChange != null)
              TextButton(
                onPressed: onChange,
                child: const Text(
                  'Change playlist',
                  style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            const Spacer(),
            LiveClock(style: style.copyWith(color: Colors.white)),
          ],
        ),
        const SizedBox(height: 2),
        Text('Version $version. $notice', style: style.copyWith(fontSize: 12)),
      ],
    );
  }
}
