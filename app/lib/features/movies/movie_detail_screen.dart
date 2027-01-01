import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../blocs/content_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/common.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/smart_image.dart';
import '../../widgets/title_bar.dart';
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

  Future<void> _play() async {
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
          startAt: _progress.isEmpty ? Duration.zero : _progress.first.position,
        ),
      ),
    );
    if (mounted && context.mounted) {
      context.read<ContentBloc>().add(const ContentWatchStateReloaded());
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
    final palette = context.palette;
    final config = getIt<AppConfig>();
    final theme = context.watch<SettingsBloc>().state.theme;
    // A phone cannot spare 250 pixels for a poster beside the plot: that leaves
    // about 110 for the text. The poster becomes a thumbnail instead.
    final compact = WindowClass.of(context).isCompact;

    return Scaffold(
      body: AppBackground(
        image: theme.background,
        scrim: 0.6,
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
                  : compact
                      ? MovieDetailMobileBody(
                          movie: _movie,
                          favorite: _favorite,
                          progress: _progress.isEmpty ? null : _progress.first,
                          onPlay: _play,
                          onToggleFavorite: _toggleFavorite,
                          onTrailer:
                              _movie.youtubeTrailer.isEmpty ? null : _openTrailer,
                        )
                      : SingleChildScrollView(
                      padding: EdgeInsets.all(compact ? 14 : 22),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: compact ? 120 : 250,
                            child: Column(
                              children: [
                                AspectRatio(
                                  aspectRatio: 2 / 3,
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: SmartImage(
                                          path: _movie.icon,
                                          fallbackText: _movie.name,
                                          showBorder: true,
                                          borderRadius: 8,
                                        ),
                                      ),
                                      // A 120 pixel column cannot hold a button
                                      // and a heart side by side without the
                                      // button's own label wrapping, so on a
                                      // phone the heart moves onto the corner
                                      // of the poster.
                                      if (compact)
                                        Positioned(
                                          right: 6,
                                          top: 6,
                                          child: GestureDetector(
                                            onTap: _toggleFavorite,
                                            child: Container(
                                              padding: const EdgeInsets.all(5),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.55),
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                _favorite ? Icons.favorite : Icons.favorite_border,
                                                size: 16,
                                                color: _favorite ? AppColors.red : Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (compact)
                                  SizedBox(
                                    width: double.infinity,
                                    child: AccentButton(
                                      label: 'Play',
                                      icon: Icons.play_arrow,
                                      compact: true,
                                      onPressed: _play,
                                    ),
                                  )
                                else
                                  Row(
                                    children: [
                                      Expanded(
                                        child: AccentButton(
                                          label: 'Play',
                                          icon: Icons.play_arrow,
                                          onPressed: _play,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Tooltip(
                                        message: _favorite ? 'Remove from favourites' : 'Add to favourites',
                                        child: IconButton(
                                          onPressed: _toggleFavorite,
                                          icon: Icon(
                                            _favorite ? Icons.favorite : Icons.favorite_border,
                                            color: _favorite ? AppColors.red : AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(width: compact ? 14 : 26),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _movie.name,
                                  style: TextStyle(
                                    color: palette.accent,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (_movie.rating5Based > 0)
                                      _Chip(
                                        icon: Icons.star,
                                        label: _movie.rating5Based.toStringAsFixed(1),
                                      ),
                                    if (_movie.releaseDate.isNotEmpty)
                                      _Chip(icon: Icons.calendar_today, label: _movie.releaseDate),
                                    if (_movie.duration.isNotEmpty)
                                      _Chip(icon: Icons.schedule, label: _movie.duration),
                                    if (_movie.containerExtension.isNotEmpty)
                                      _Chip(
                                        icon: Icons.high_quality,
                                        label: _movie.containerExtension.toUpperCase(),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                                if (_progress.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Continue watching',
                                          style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                                        ),
                                        const SizedBox(height: 6),
                                        LinearProgressIndicator(
                                          value: _progress.first.percent,
                                          minHeight: 4,
                                          backgroundColor: Colors.white12,
                                          valueColor: AlwaysStoppedAnimation(palette.accent),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (_movie.plot.isNotEmpty) ...[
                                  const _SectionLabel('Plot'),
                                  Text(
                                    _movie.plot,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12.5,
                                      height: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                if (_movie.genre.isNotEmpty)
                                  InfoRow(label: 'Genre', value: _movie.genre),
                                if (_movie.director.isNotEmpty)
                                  InfoRow(label: 'Director', value: _movie.director),
                                if (_movie.cast.isNotEmpty) InfoRow(label: 'Cast', value: _movie.cast),
                                if (_movie.youtubeTrailer.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  OutlineButtonX(
                                    label: 'Watch trailer',
                                    icon: Icons.ondemand_video,
                                    onPressed: _openTrailer,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The phone movie page: poster first, full-width type and actions, one scroll.
class MovieDetailMobileBody extends StatelessWidget {
  const MovieDetailMobileBody({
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
  final VoidCallback onPlay;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onTrailer;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final posterWidth = math.min(240.0, MediaQuery.sizeOf(context).width - 32);
    final progress = this.progress;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: SizedBox(
              width: posterWidth,
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: SmartImage(
                        path: movie.icon,
                        fallbackText: movie.name,
                        showBorder: true,
                        borderRadius: 8,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: GestureDetector(
                        onTap: onToggleFavorite,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            favorite ? Icons.favorite : Icons.favorite_border,
                            size: 18,
                            color: favorite ? AppColors.red : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            movie.name,
            style: TextStyle(
              color: palette.accent,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
          if (movie.genre.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              movie.genre,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 14),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (movie.rating5Based > 0)
                _Chip(
                  icon: Icons.star,
                  label: movie.rating5Based.toStringAsFixed(1),
                  large: true,
                ),
              if (movie.releaseDate.isNotEmpty)
                _Chip(icon: Icons.calendar_today, label: movie.releaseDate, large: true),
              if (movie.duration.isNotEmpty)
                _Chip(icon: Icons.schedule, label: movie.duration, large: true),
              if (movie.containerExtension.isNotEmpty)
                _Chip(
                  icon: Icons.high_quality,
                  label: movie.containerExtension.toUpperCase(),
                  large: true,
                ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 14),
            const Text(
              'Continue watching',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: progress.percent,
              minHeight: 5,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation(palette.accent),
            ),
          ],
          const SizedBox(height: 16),
          AccentButton(
            label: 'Play',
            icon: Icons.play_arrow,
            large: true,
            onPressed: onPlay,
          ),
          if (movie.plot.isNotEmpty) ...[
            const SizedBox(height: 22),
            const _SectionLabel('Plot'),
            Text(
              movie.plot,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                height: 1.55,
              ),
            ),
          ],
          if (movie.director.isNotEmpty) ...[
            const SizedBox(height: 14),
            InfoRow(label: 'Director', value: movie.director),
          ],
          if (movie.cast.isNotEmpty) InfoRow(label: 'Cast', value: movie.cast),
          if (onTrailer != null) ...[
            const SizedBox(height: 18),
            OutlineButtonX(
              label: 'Watch trailer',
              icon: Icons.ondemand_video,
              onPressed: onTrailer,
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: palette.accent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, this.large = false});

  final IconData icon;
  final String label;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 9, vertical: large ? 5 : 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: large ? 14 : 12, color: palette.accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: large ? 12.5 : 11.5,
            ),
          ),
        ],
      ),
    );
  }
}
