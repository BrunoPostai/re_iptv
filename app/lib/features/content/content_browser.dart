import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/content_bloc.dart';
import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/category_chips.dart';
import '../../widgets/category_drawer.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/search_field.dart';
import '../../widgets/title_bar.dart';
import '../movies/movie_detail_screen.dart';
import '../series/series_detail_screen.dart';
import 'catalogue_shelves.dart';

/// Shared catalogue browser used by the Movies and Series screens:
/// a shelf per category, or a grid of everything in one.
class ContentBrowserScreen extends StatelessWidget {
  const ContentBrowserScreen({
    super.key,
    required this.kind,
    required this.heading,
    this.onMenu,
  });

  final ContentKind kind;
  final String heading;

  /// Opens the shell's More menu. Null when this screen is pushed on its own.
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsBloc>().state;

    // The phone keeps this screen alive while the playlist is changed elsewhere, and
    // everything on it, down to the search typed, belongs to the playlist it was
    // opened for. A new key starts it again for the new one.
    final playlistId = context.select((PlaylistBloc bloc) => bloc.state.active?.id);
    return BlocProvider<ContentBloc>(
      key: ValueKey(playlistId),
      create: (_) => ContentBloc(
        getIt<ContentRepository>(),
        getIt<PlaylistRepository>(),
      )..add(ContentStarted(kind, sortType: settings.sortType)),
      child: _BrowserBody(kind: kind, heading: heading, onMenu: onMenu),
    );
  }
}

class _BrowserBody extends StatefulWidget {
  const _BrowserBody({required this.kind, required this.heading, this.onMenu});

  final ContentKind kind;
  final String heading;
  final VoidCallback? onMenu;

  @override
  State<_BrowserBody> createState() => _BrowserBodyState();
}

class _BrowserBodyState extends State<_BrowserBody> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Whether the whole catalogue is laid out as one grid instead of shelves.
  bool _asGrid = false;

  Future<void> _open(Widget page) async {
    final bloc = context.read<ContentBloc>();
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (!bloc.isClosed) bloc.add(const ContentWatchStateReloaded());
  }

  void _openMovie(Movie movie) => _open(MovieDetailScreen(movie: movie));

  void _openSeries(Series series) => _open(SeriesDetailScreen(series: series));

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    final compact = WindowClass.of(context).isCompact;

    return BlocConsumer<ContentBloc, ContentState>(
      // With nothing saved the screen itself shows the error instead.
      listenWhen: (previous, current) =>
          previous.error != current.error && current.error != null && current.rows.isNotEmpty,
      listener: (context, _) => showRefreshFailed(context),
      builder: (context, state) {
        final bloc = context.read<ContentBloc>();
        void select(String id) => bloc.add(ContentCategorySelected(id));
        // A playlist without categories has nothing to make shelves of.
        final everything = state.selectedCategoryId == ContentState.allCategoryId &&
            state.query.trim().isEmpty &&
            state.rows.any((row) => !row.pseudo);
        return Scaffold(
          key: _scaffoldKey,
          drawer: CategoryDrawer(
            rows: state.rows,
            selectedId: state.selectedCategoryId,
            onSelected: select,
            isHidden: settings.isHidden,
          ),
          body: AppBackground(
            image: settings.theme.background,
            child: Column(
              children: [
                AppTitleBar(
                  title: config.branding.windowTitle,
                  logo: settings.theme.logoSmallFor(config.branding),
                  onMenu: widget.onMenu,
                  onBack:
                      widget.onMenu == null ? () => Navigator.of(context).maybePop() : null,
                ),
                ScreenHeader(
                  heading: ScreenHeading(title: widget.heading),
                  search: SearchField(
                    width: compact ? null : 250,
                    hint: settings.l10n.t('search_hint'),
                    onChanged: (value) => bloc.add(ContentQueryChanged(value)),
                  ),
                  controls: [
                    SortDropdown(
                      value: state.sortType,
                      onChanged: (value) {
                        bloc.add(ContentSortChanged(value));
                        context.read<SettingsBloc>().add(SortTypeChanged(value));
                      },
                    ),
                    if (everything)
                      IconButton(
                        tooltip: _asGrid ? 'Show by category' : 'Show as one grid',
                        onPressed: () => setState(() => _asGrid = !_asGrid),
                        icon: Icon(
                          _asGrid ? Icons.view_stream_outlined : Icons.grid_view,
                          color: context.palette.muted,
                          size: 20,
                        ),
                      ),
                    IconButton(
                      tooltip: 'Reload from server',
                      onPressed: () => bloc.add(const ContentRefreshed()),
                      icon: Icon(Icons.refresh, color: context.palette.muted, size: 20),
                    ),
                  ],
                  chips: CategoryChips(
                    rows: state.rows,
                    selectedId: state.selectedCategoryId,
                    isHidden: settings.isHidden,
                    onSelected: select,
                    onMore: () => _scaffoldKey.currentState?.openDrawer(),
                  ),
                ),
                Expanded(
                  child: _content(
                    state,
                    shelves: everything && !_asGrid,
                    isHidden: settings.isHidden,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content(
    ContentState state, {
    required bool shelves,
    required bool Function(String id) isHidden,
  }) {
    final bloc = context.read<ContentBloc>();
    if (state.loading && state.rows.isEmpty) {
      return const LoadingBlock(message: 'Loading catalogue...');
    }
    if (state.error != null && state.rows.isEmpty) {
      return ErrorBlock(
        message: state.error!,
        onRetry: () => bloc.add(const ContentRefreshed()),
      );
    }
    final movies = widget.kind == ContentKind.movie;
    final count = movies ? state.movies.length : state.series.length;
    if (count == 0) {
      return EmptyBlock(
        message: state.query.trim().isNotEmpty
            ? 'Nothing matches "${state.query.trim()}".'
            : movies
                ? 'No movies in this category.'
                : 'No series in this category.',
        icon: movies ? Icons.movie_outlined : Icons.video_library_outlined,
      );
    }
    if (shelves) {
      return CatalogueShelves(
        kind: widget.kind,
        categories: [
          for (final row in state.rows)
            if (!row.pseudo) Category(id: row.id, name: row.name),
        ],
        movies: state.movies,
        series: state.series,
        progress: state.progress,
        isHidden: isHidden,
        onMovie: _openMovie,
        onSeries: _openSeries,
        onSeeAll: (category) => bloc.add(ContentCategorySelected(category.id)),
      );
    }

    final started = {
      for (final item in state.progress.reversed)
        movies ? item.id : '${item.parentId}': item.percent,
    };
    final inset = pageInset(context);
    return PosterGrid(
      // A new category starts at its top rather than where the last one was.
      key: PageStorageKey('posters-${state.selectedCategoryId}'),
      padding: EdgeInsets.fromLTRB(inset, 18, inset, 24),
      itemCount: count,
      itemBuilder: (context, index) {
        final (id, title, image, date, rating, open) = movies
            ? switch (state.movies[index]) {
                final m => (
                    m.streamId,
                    m.name,
                    m.icon,
                    m.releaseDate,
                    m.rating5Based,
                    () => _openMovie(m),
                  ),
              }
            : switch (state.series[index]) {
                final s => (
                    s.seriesId,
                    s.name,
                    s.cover,
                    s.releaseDate,
                    s.rating5Based,
                    () => _openSeries(s),
                  ),
              };
        return PosterCard(
          key: ValueKey(id),
          title: title,
          image: image,
          detail: PosterCard.detailOf(date, rating),
          favorite: state.favorites.contains('$id'),
          onToggleFavorite: () => bloc.add(ContentFavoriteToggled(id)),
          progress: started['$id'],
          watched: state.watched.contains('$id'),
          onTap: open,
        );
      },
    );
  }
}
