import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../blocs/settings_bloc.dart';
import '../../core/utils/formatters.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/common.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/hero_panel.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/title_bar.dart';
import '../home/home_picks.dart';
import '../player/player_screen.dart';

/// Movie detail: artwork, metadata and playback entry point.
class MovieDetailScreen extends StatefulWidget {
  const MovieDetailScreen({super.key, required this.movie});

  final Movie movie;

  @override
  State<MovieDetailScreen> createState() => _MovieDetailScreenState();
}

class _MovieDetailScreenState extends State<MovieDetailScreen> {
  late Movie _movie = widget.movie;
  bool _loading = true;
  bool _favorite = false;
  List<WatchProgress> _progress = const [];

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
    // Watch state first, and on its own: it comes from the local store, so it
    // needs no provider call. Read behind `movieInfo` it arrived whenever that
    // call happened to answer — and coming back from the player in the meantime
    // showed a page with no "Continue watching" bar whose play button started
    // the film over, until the page was opened again.
    await _refreshWatchState();
    final info = await getIt<ContentRepository>().movieInfo(playlist, widget.movie);
    if (!mounted) return;
    setState(() => _movie = info);
  }

  /// Reads this film's favourite flag and resume position from the local store.
  ///
  /// Called on load and again as the player pops, which is safe precisely
  /// because it touches no network.
  Future<void> _refreshWatchState() async {
    final playlist = _playlist;
    if (playlist == null) return;
    final content = getIt<ContentRepository>();
    final favorite = await content.isFavorite(playlist, ContentKind.movie, widget.movie.streamId);
    final progress = await content.continueWatching(playlist, ContentKind.movie);
    if (!mounted) return;
    setState(() {
      _favorite = favorite;
      _progress = progress.where((p) => p.id == '${widget.movie.streamId}').toList();
      _loading = false;
    });
  }

  Future<void> _toggleFavorite() async {
    final playlist = _playlist;
    if (playlist == null) return;
    final added = await getIt<ContentRepository>()
        .toggleFavorite(playlist, ContentKind.movie, _movie.streamId);
    if (mounted) setState(() => _favorite = added);
  }

  Future<void> _play({required bool resume}) async {
    final playlist = _playlist;
    if (playlist == null) return;
    final source = getIt<PlaylistRepository>().sourceFor(playlist);
    final url = source.movieUrl(_movie);
    if (url.isEmpty) return;
    // The film as it was listed: the provider's details may leave the category out.
    if (!await unlockCategory(context, widget.movie.categoryId) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: _movie.name,
            subtitle: _movie.genre,
            image: _movie.icon,
            url: url,
            streamId: _movie.streamId,
            kind: 'movie',
            parentId: _movie.streamId,
            containerExtension: _movie.containerExtension,
          ),
          startAt: resume && _progress.isNotEmpty ? _progress.first.position : Duration.zero,
        ),
      ),
    );
    if (mounted && context.mounted) {
      // Only the watch state: the film's metadata has not changed, and asking
      // for it again would leave the bar and the resume position behind a
      // provider call that can be slow right after a stream has closed.
      await _refreshWatchState();
    }
  }

  Future<void> _openTrailer() async {
    final id = _movie.youtubeTrailer;
    if (id.isEmpty) return;
    final uri = Uri.parse('https://www.youtube.com/watch?v=$id');
    if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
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
                  ? const LoadingBlock(message: 'Loading details...')
                  : MovieDetailBody(
                      movie: _movie,
                      favorite: _favorite,
                      progress: _progress.isEmpty ? null : _progress.first,
                      onPlay: _play,
                      onToggleFavorite: _toggleFavorite,
                      onTrailer: _movie.youtubeTrailer.isEmpty ? null : _openTrailer,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A film's page: the picture with what to press, then everything about it.
class MovieDetailBody extends StatelessWidget {
  const MovieDetailBody({
    super.key,
    required this.movie,
    required this.favorite,
    required this.progress,
    required this.onPlay,
    required this.onToggleFavorite,
    required this.onTrailer,
  });

  final Movie movie;
  final bool favorite;
  final WatchProgress? progress;
  final void Function({required bool resume}) onPlay;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onTrailer;

  @override
  Widget build(BuildContext context) {
    final compact = WindowClass.of(context).isCompact;
    final inset = pageInset(context);
    final progress = this.progress;
    final height = compact ? 50.0 : 46.0;
    final startOver = progress == null
        ? null
        : PillButton(
            label: 'From the start',
            height: height,
            onPressed: () => onPlay(resume: false),
          );
    final trailer = onTrailer == null
        ? null
        : PillButton(label: 'Watch trailer', height: height, onPressed: onTrailer);
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        HeroPanel(
          compact: compact,
          title: movie.name,
          image: movie.icon,
          backdrop: firstBackdrop(movie.backdropPath),
          details: [
            FactLine([
              ?yearOf(movie.releaseDate),
              if (movie.duration.isNotEmpty) formatLength(movie.duration),
              if (movie.rating5Based > 0) 'rated ${movie.rating5Based.toStringAsFixed(1)}',
            ]),
            if (movie.genre.isNotEmpty) FactLine([movie.genre], quiet: true),
            if (progress != null) HeroProgress(progress: progress),
          ],
          actions: [
            PillButton(
              primary: true,
              height: height,
              icon: Icons.play_arrow_rounded,
              label: progress == null ? 'Play' : 'Resume',
              onPressed: () => onPlay(resume: true),
            ),
            if (!compact) ...[?startOver, ?trailer],
            FavouriteButton(on: favorite, size: height, onPressed: onToggleFavorite),
          ],
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // On a phone these do not fit beside the button that matters.
              if (compact && (startOver != null || trailer != null))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      for (final (index, button) in [?startOver, ?trailer].indexed) ...[
                        if (index > 0) const SizedBox(width: 10),
                        Expanded(child: button),
                      ],
                    ],
                  ),
                ),
              if (movie.plot.isNotEmpty) PlotText(movie.plot),
              const SizedBox(height: 10),
              if (movie.director.isNotEmpty) InfoRow(label: 'Director', value: movie.director),
              if (movie.cast.isNotEmpty) InfoRow(label: 'Cast', value: movie.cast),
              if (movie.containerExtension.isNotEmpty)
                InfoRow(label: 'Format', value: movie.containerExtension.toUpperCase()),
            ],
          ),
        ),
      ],
    );
  }
}
