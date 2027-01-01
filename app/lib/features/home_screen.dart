import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../blocs/playlist_bloc.dart';
import '../blocs/settings_bloc.dart';
import '../core/config/app_config.dart';
import '../core/di/injector.dart';
import '../core/theme/app_theme.dart';
import '../data/models/models.dart';
import '../data/repositories/content_repository.dart';
import '../data/repositories/playlist_repository.dart';
import '../data/sources/playlist_source.dart';
import '../widgets/common.dart';
import '../widgets/title_bar.dart';
import 'home/home_content.dart';
import 'movies/movie_detail_screen.dart';
import 'series/series_detail_screen.dart';

/// Landing tab: a continue-watching hero and shelves for movies and series.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.onMenu});

  /// Opens the shell's More menu. Null when this screen is pushed on its own.
  final VoidCallback? onMenu;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _version = '1.0.5';
  bool _loading = true;
  List<WatchProgress> _progress = const [];
  List<Movie> _movies = const [];
  List<Series> _series = const [];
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
  void dispose() {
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
    _activePlaylistId = playlist?.id;
    if (playlist == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _progress = const [];
          _movies = const [];
          _series = const [];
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
    ]);
    if (!mounted || generation != _loadGeneration) return;

    final progress = <WatchProgress>[
      ...results[0] as List<WatchProgress>,
      ...results[1] as List<WatchProgress>,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    setState(() {
      _progress = progress;
      _movies = results[2] as List<Movie>;
      _series = results[3] as List<Series>;
      _loading = false;
    });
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
      for (final movie in _movies) {
        if ('${movie.streamId}' == item.id) {
          await _openMovie(movie);
          return;
        }
      }
      return;
    }
    for (final series in _series) {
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

    return Scaffold(
      body: AppBackground(
        image: settings.theme.background,
        child: BlocListener<PlaylistBloc, PlaylistState>(
          listenWhen: (previous, current) => previous.active?.id != current.active?.id,
          listener: (context, state) {
            if (state.active?.id != _activePlaylistId) _load();
          },
          child: Column(
            children: [
              AppTitleBar(
                title: '${config.branding.windowTitle}  v$_version',
                logo: settings.theme.logoSmallFor(config.branding),
                onMenu: widget.onMenu,
              ),
              Expanded(
                child: _loading
                    ? const LoadingBlock(message: 'Loading your library...')
                    : HomeContent(
                        progress: _progress,
                        movies: _movies,
                        series: _series,
                        onProgress: _openProgress,
                        onMovie: _openMovie,
                        onSeries: _openSeries,
                      ),
              ),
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
}
