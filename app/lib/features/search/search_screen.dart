import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/constants.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/storage/app_storage.dart';
import '../../widgets/common.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/search_field.dart';
import '../../widgets/title_bar.dart';
import '../live/guide_loader.dart';
import '../live/live_screen.dart';
import '../movies/movie_detail_screen.dart';
import '../movies/movies_screen.dart';
import '../player/player_screen.dart';
import '../series/series_detail_screen.dart';
import '../series/series_screen.dart';
import 'search_landing.dart';
import 'search_results.dart';

/// Search across live channels, movies and series.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  String _query = '';
  bool _loading = false;

  List<String> _recent = const [];
  int _channelCount = 0;
  int _movieCount = 0;
  int _seriesCount = 0;

  List<Channel> _channels = const [];
  List<Movie> _movies = const [];
  List<Series> _series = const [];

  late final GuideLoader _guide = GuideLoader((streamId) async {
    final playlist = _playlist;
    if (playlist == null) return const [];
    return getIt<ContentRepository>().shortEpg(playlist, streamId);
  });

  Playlist? get _playlist => getIt<PlaylistRepository>().active;

  @override
  void initState() {
    super.initState();
    _recent = getIt<AppStorage>().readStringList(StoreKeys.recentlySearched);
    _loadCounts();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _guide.dispose();
    super.dispose();
  }

  /// Catalogue sizes for the Browse rows. The repository already holds these.
  Future<void> _loadCounts() async {
    final playlist = _playlist;
    if (playlist == null) return;
    final repo = getIt<ContentRepository>();
    final channels = await repo.channels(playlist);
    final movies = await repo.movies(playlist);
    final series = await repo.series(playlist);
    if (!mounted) return;
    setState(() {
      _channelCount = channels.length;
      _movieCount = movies.length;
      _seriesCount = series.length;
    });
  }

  void _onQuery(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() {
        _channels = const [];
        _movies = const [];
        _series = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(searchDebounce, _search);
  }

  Future<void> _search() async {
    final playlist = _playlist;
    final query = _query.trim();
    if (playlist == null) return;
    if (query.length < 2) {
      setState(() {
        _channels = const [];
        _movies = const [];
        _series = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    final content = getIt<ContentRepository>();
    final results = await Future.wait([
      content.searchChannels(playlist, query),
      content.searchMovies(playlist, query),
      content.searchSeries(playlist, query),
    ]);
    if (!mounted) return;
    _remember(query);
    setState(() {
      _channels = results[0] as List<Channel>;
      _movies = results[1] as List<Movie>;
      _series = results[2] as List<Series>;
      _loading = false;
    });
  }

  void _remember(String query) {
    final next = [query, ..._recent.where((item) => item != query)].take(8).toList();
    if (next.length == _recent.length && next.first == _recent.first) return;
    setState(() => _recent = next);
    getIt<AppStorage>().writeStringList(StoreKeys.recentlySearched, next);
  }

  void _useRecent(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _onQuery(query);
  }

  Future<void> _playChannel(Channel channel) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final url = getIt<PlaylistRepository>().sourceFor(playlist).liveUrl(channel);
    if (url.isEmpty) return;
    if (!await unlockCategory(context, channel.categoryId) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: channel.name,
            image: channel.icon,
            url: url,
            isLive: true,
            streamId: channel.streamId,
            kind: 'live',
          ),
        ),
      ),
    );
  }

  Future<void> _openMovie(Movie movie) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => MovieDetailScreen(movie: movie)),
    );
  }

  Future<void> _openSeries(Series series) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SeriesDetailScreen(series: series)),
    );
  }

  void _browse(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    final compact = WindowClass.of(context).isCompact;
    final query = _query.trim();

    return Scaffold(
      body: AppBackground(
        image: settings.theme.background,
        child: Column(
          children: [
            AppTitleBar(
              title: config.branding.windowTitle,
              logo: settings.theme.logoSmallFor(config.branding),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            ScreenHeader(
              heading: ScreenHeading(title: settings.l10n.t('search')),
              search: SearchField(
                controller: _controller,
                width: compact ? null : 420,
                hint: settings.l10n.t('search_hint'),
                onChanged: _onQuery,
                onSubmitted: (_) => _search(),
              ),
            ),
            Expanded(
              child: query.isEmpty
                  ? SearchLanding(
                      recent: _recent,
                      channelCount: _channelCount,
                      movieCount: _movieCount,
                      seriesCount: _seriesCount,
                      onRecent: _useRecent,
                      onChannels: () => _browse(const LiveScreen()),
                      onMovies: () => _browse(const MoviesScreen()),
                      onSeries: () => _browse(const SeriesScreen()),
                    )
                  : _loading
                      ? const LoadingBlock(message: 'Searching...')
                      : SearchResults(
                          channels: _channels,
                          movies: _movies,
                          series: _series,
                          onChannel: _playChannel,
                          onMovie: _openMovie,
                          onSeries: _openSeries,
                          guide: _guide,
                          isHidden: settings.isHidden,
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
