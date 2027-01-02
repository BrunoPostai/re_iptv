import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/constants.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';

/// A row in the category sidebar (may be a synthetic row such as "ALL").
class CategoryRow extends Equatable {
  final String id;
  final String name;
  final int count;
  final bool pseudo;

  const CategoryRow({
    required this.id,
    required this.name,
    required this.count,
    this.pseudo = false,
  });

  @override
  List<Object?> get props => [id, name, count, pseudo];
}

class ContentState extends Equatable {
  final ContentKind kind;
  final bool loading;
  final String? error;
  final List<CategoryRow> rows;
  final List<Channel> channels;
  final List<Movie> movies;
  final List<Series> series;
  final List<WatchProgress> progress;
  final String selectedCategoryId;
  final String query;
  final String sortType;
  final Set<String> favorites;

  /// Ids of the items in this kind that have been watched to the end, which is
  /// what the check on a poster card is drawn from.
  final Set<String> watched;

  const ContentState({
    required this.kind,
    this.loading = false,
    this.error,
    this.rows = const [],
    this.channels = const [],
    this.movies = const [],
    this.series = const [],
    this.progress = const [],
    this.selectedCategoryId = allCategoryId,
    this.query = '',
    this.sortType = 'default',
    this.favorites = const {},
    this.watched = const {},
  });

  static const continueCategoryId = '_continue';
  static const favoritesCategoryId = '_favorites';
  static const allCategoryId = '_all';

  bool get isEmpty =>
      !loading && channels.isEmpty && movies.isEmpty && series.isEmpty;

  ContentState copyWith({
    ContentKind? kind,
    bool? loading,
    String? error,
    bool clearError = false,
    List<CategoryRow>? rows,
    List<Channel>? channels,
    List<Movie>? movies,
    List<Series>? series,
    List<WatchProgress>? progress,
    String? selectedCategoryId,
    String? query,
    String? sortType,
    Set<String>? favorites,
    Set<String>? watched,
  }) =>
      ContentState(
        kind: kind ?? this.kind,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        rows: rows ?? this.rows,
        channels: channels ?? this.channels,
        movies: movies ?? this.movies,
        series: series ?? this.series,
        progress: progress ?? this.progress,
        selectedCategoryId: selectedCategoryId ?? this.selectedCategoryId,
        query: query ?? this.query,
        sortType: sortType ?? this.sortType,
        favorites: favorites ?? this.favorites,
        watched: watched ?? this.watched,
      );

  @override
  List<Object?> get props => [
        kind,
        loading,
        error,
        rows,
        channels,
        movies,
        series,
        progress,
        selectedCategoryId,
        query,
        sortType,
        favorites,
        watched,
      ];
}

abstract class ContentEvent extends Equatable {
  const ContentEvent();
  @override
  List<Object?> get props => [];
}

class ContentStarted extends ContentEvent {
  const ContentStarted(this.kind, {this.sortType = 'default'});
  final ContentKind kind;
  final String sortType;
  @override
  List<Object?> get props => [kind, sortType];
}

class ContentCategorySelected extends ContentEvent {
  const ContentCategorySelected(this.categoryId);
  final String categoryId;
  @override
  List<Object?> get props => [categoryId];
}

class ContentQueryChanged extends ContentEvent {
  const ContentQueryChanged(this.query);
  final String query;
  @override
  List<Object?> get props => [query];
}

class ContentSortChanged extends ContentEvent {
  const ContentSortChanged(this.sortType);
  final String sortType;
  @override
  List<Object?> get props => [sortType];
}

class ContentFavoriteToggled extends ContentEvent {
  const ContentFavoriteToggled(this.id);
  final int id;
  @override
  List<Object?> get props => [id];
}

class ContentRefreshed extends ContentEvent {
  const ContentRefreshed();
}

/// The saved catalogue has been replaced, whoever asked for it.
class ContentCatalogueUpdated extends ContentEvent {
  const ContentCatalogueUpdated();
}

/// Refreshes only the watch-state lists — favourites and continue-watching —
/// without re-reading and re-decoding the whole catalogue.
///
/// Leaving the player, or coming back from a detail screen, only changes watch
/// state, but re-reading the catalogue re-parses every channel, movie and
/// series, which freezes the UI for a moment on a large playlist. Use
/// [ContentRefreshed] instead when the provider itself needs re-reading.
class ContentWatchStateReloaded extends ContentEvent {
  const ContentWatchStateReloaded();
}

class ContentProgressSaved extends ContentEvent {
  const ContentProgressSaved(this.progress);
  final WatchProgress progress;
  @override
  List<Object?> get props => [progress];
}

class ContentBloc extends Bloc<ContentEvent, ContentState> {
  ContentBloc(this._content, this._playlists) : super(const ContentState(kind: ContentKind.live)) {
    on<ContentStarted>(_onStarted);
    on<ContentCategorySelected>(_onSelected);
    on<ContentQueryChanged>(_onQueryChanged);
    on<ContentSortChanged>(_onSortChanged);
    on<ContentFavoriteToggled>(_onFavoriteToggled);
    on<ContentRefreshed>(_onRefreshed);
    on<ContentWatchStateReloaded>(_onWatchStateReloaded);
    on<ContentProgressSaved>(_onProgressSaved);
    on<ContentCatalogueUpdated>((event, emit) => _load(state.kind, emit, quiet: true));
    _updates = _content.updates.listen((playlistId) {
      if (playlistId == _active?.id) add(const ContentCatalogueUpdated());
    });
  }

  late final StreamSubscription<String> _updates;

  @override
  Future<void> close() async {
    await _updates.cancel();
    return super.close();
  }

  final ContentRepository _content;
  final PlaylistRepository _playlists;

  List<Category> _categories = const [];
  List<Channel> _allChannels = const [];
  List<Movie> _allMovies = const [];
  List<Series> _allSeries = const [];
  List<String> _favoriteIds = const [];

  /// Bumped by every query change, and by anything that supersedes a pending one,
  /// so that only the last of them filters the catalogue.
  int _queryGeneration = 0;

  /// Bumped by every load, so that one overtaken by a later load does not put the
  /// older catalogue back.
  int _loadGeneration = 0;

  Playlist? get _active => _playlists.active;

  /// Drops a pending filter: the state it was queued for no longer applies.
  void _cancelPendingFilter() => _queryGeneration++;

  /// [quiet] leaves the lists on screen until the new ones are ready.
  Future<void> _load(ContentKind kind, Emitter<ContentState> emit, {bool quiet = false}) async {
    final generation = ++_loadGeneration;
    final playlist = _active;
    if (playlist == null) {
      emit(state.copyWith(kind: kind, loading: false, rows: const [], channels: const [], movies: const [], series: const []));
      return;
    }
    if (!quiet) emit(state.copyWith(kind: kind, loading: true, clearError: true));
    try {
      final categories = await _content.categories(playlist, kind);
      final channels =
          kind == ContentKind.live ? await _content.channels(playlist) : const <Channel>[];
      final movies = kind == ContentKind.movie ? await _content.movies(playlist) : const <Movie>[];
      final series =
          kind == ContentKind.series ? await _content.series(playlist) : const <Series>[];
      final favorites = await _content.favorites(playlist, kind);
      final watched = await _content.watched(playlist, kind);
      final progress = kind == ContentKind.live
          ? const <WatchProgress>[]
          : await _content.continueWatching(playlist, kind);
      if (generation != _loadGeneration) return;
      _categories = categories;
      _allChannels = channels;
      _allMovies = movies;
      _allSeries = series;
      _favoriteIds = favorites;
      // The category being looked at may be gone from the new catalogue.
      final selected = state.selectedCategoryId;
      final kept = const {
            ContentState.allCategoryId,
            ContentState.favoritesCategoryId,
            ContentState.continueCategoryId,
          }.contains(selected) ||
          categories.any((c) => c.id == selected);
      emit(state.copyWith(
        selectedCategoryId: kept ? selected : ContentState.allCategoryId,
        progress: progress,
        favorites: _favoriteIds.toSet(),
        watched: watched.toSet(),
      ));
      _emitFiltered(emit, loading: false);
    } catch (error) {
      if (generation != _loadGeneration) return;
      emit(state.copyWith(loading: false, error: withoutAddresses(error)));
    }
  }

  void _emitFiltered(Emitter<ContentState> emit, {bool? loading}) {
    final query = state.query.trim().toLowerCase();
    final selected = state.selectedCategoryId;

    // The ids to pick up where the viewer left off, latest first. Several started
    // episodes are one series, and a channel is never half-watched: what stands in
    // for it there is the list of channels last viewed.
    final continued = switch (state.kind) {
      ContentKind.live => state.watched,
      ContentKind.movie => {for (final p in state.progress) p.id},
      ContentKind.series => {for (final p in state.progress) '${p.parentId}'},
    };

    List<T> continuedIn<T>(List<T> source, String Function(T) id) {
      final started = {
        for (final e in source)
          if (continued.contains(id(e))) id(e): e,
      };
      return [for (final key in continued) ?started[key]];
    }

    List<T> favoritesIn<T>(List<T> source, String Function(T) id) =>
        // `state.favorites` is a Set, so membership stays O(1) per item.
        source.where((e) => state.favorites.contains(id(e))).toList();

    // [id] is the item's own, which is what favourites and watch state are kept
    // under; [category] is where the provider files it.
    List<T> filter<T>(
      List<T> source,
      String Function(T) id,
      String Function(T) category,
      String Function(T) name,
    ) {
      if (query.isNotEmpty) {
        return source.where((e) => name(e).toLowerCase().contains(query)).toList();
      }
      switch (selected) {
        case ContentState.allCategoryId:
          return source.toList();
        case ContentState.favoritesCategoryId:
          return favoritesIn(source, id);
        case ContentState.continueCategoryId:
          return continuedIn(source, id);
        default:
          return source.where((e) => category(e) == selected).toList();
      }
    }

    void sortBy<T>(List<T> list, String Function(T) name, String Function(T) added, double Function(T) rating) {
      switch (state.sortType) {
        case 'a-z':
          list.sort((a, b) => name(a).toLowerCase().compareTo(name(b).toLowerCase()));
          break;
        case 'z-a':
          list.sort((a, b) => name(b).toLowerCase().compareTo(name(a).toLowerCase()));
          break;
        case 'added':
          list.sort((a, b) => added(b).compareTo(added(a)));
          break;
        case 'rating':
          list.sort((a, b) => rating(b).compareTo(rating(a)));
          break;
      }
    }

    String channelId(Channel c) => '${c.streamId}';
    String movieId(Movie m) => '${m.streamId}';
    String seriesId(Series s) => '${s.seriesId}';

    final channels =
        filter<Channel>(_allChannels, channelId, (c) => c.categoryId, (c) => c.name);
    final movies = filter<Movie>(_allMovies, movieId, (m) => m.categoryId, (m) => m.name);
    final series = filter<Series>(_allSeries, seriesId, (s) => s.categoryId, (s) => s.name);
    sortBy(movies, (m) => m.name, (m) => m.added, (m) => m.rating5Based);
    sortBy(series, (s) => s.name, (s) => s.lastModified, (s) => s.rating5Based);

    // Counted in a single pass: rescanning the catalogue for every category row
    // made each emit O(categories x items), which is felt on every keystroke.
    final perCategory = <String, int>{};
    final Iterable<String> categoryIds = switch (state.kind) {
      ContentKind.live => _allChannels.map((c) => c.categoryId),
      ContentKind.movie => _allMovies.map((m) => m.categoryId),
      ContentKind.series => _allSeries.map((s) => s.categoryId),
    };
    for (final categoryId in categoryIds) {
      perCategory[categoryId] = (perCategory[categoryId] ?? 0) + 1;
    }

    // Counted from the catalogue rather than from what was saved, so that a row
    // never promises an item the provider has since dropped.
    final (favoriteCount, continuedCount) = switch (state.kind) {
      ContentKind.live => (
          favoritesIn(_allChannels, channelId).length,
          continuedIn(_allChannels, channelId).length,
        ),
      ContentKind.movie => (
          favoritesIn(_allMovies, movieId).length,
          continuedIn(_allMovies, movieId).length,
        ),
      ContentKind.series => (
          favoritesIn(_allSeries, seriesId).length,
          continuedIn(_allSeries, seriesId).length,
        ),
    };

    int countFor(String categoryId) => switch (categoryId) {
          ContentState.allCategoryId => perCategory.values.fold(0, (sum, count) => sum + count),
          ContentState.favoritesCategoryId => favoriteCount,
          ContentState.continueCategoryId => continuedCount,
          _ => perCategory[categoryId] ?? 0,
        };

    final rows = <CategoryRow>[
      CategoryRow(
        id: ContentState.continueCategoryId,
        name: state.kind == ContentKind.live ? 'Recently watched' : 'Continue watching',
        count: countFor(ContentState.continueCategoryId),
        pseudo: true,
      ),
      CategoryRow(
        id: ContentState.favoritesCategoryId,
        name: 'Favourites',
        count: countFor(ContentState.favoritesCategoryId),
        pseudo: true,
      ),
      CategoryRow(
        id: ContentState.allCategoryId,
        name: 'All',
        count: countFor(ContentState.allCategoryId),
        pseudo: true,
      ),
      for (final c in _categories)
        CategoryRow(id: c.id, name: c.name, count: countFor(c.id)),
    ];

    emit(state.copyWith(
      rows: rows,
      channels: channels,
      movies: movies,
      series: series,
      loading: loading ?? false,
    ));
  }

  Future<void> _onStarted(ContentStarted event, Emitter<ContentState> emit) async {
    // A query typed on the way in belongs to the kind being left behind.
    _cancelPendingFilter();
    emit(state.copyWith(
      kind: event.kind,
      query: '',
      selectedCategoryId: ContentState.allCategoryId,
      sortType: event.sortType,
    ));
    await _load(event.kind, emit);
  }

  Future<void> _onSelected(ContentCategorySelected event, Emitter<ContentState> emit) async {
    // Selecting a category clears the query, so a pending filter is already stale.
    _cancelPendingFilter();
    emit(state.copyWith(selectedCategoryId: event.categoryId, query: ''));
    _emitFiltered(emit);
  }

  Future<void> _onQueryChanged(ContentQueryChanged event, Emitter<ContentState> emit) async {
    emit(state.copyWith(query: event.query));
    // Filtering lower-cases the name of every item in the catalogue, so it waits
    // for typing to pause rather than running per keystroke. The query itself is
    // recorded straight away; only the filtering is deferred.
    final generation = ++_queryGeneration;
    await Future<void>.delayed(searchDebounce);
    // Another keystroke arrived while this one waited, and that one filters
    // instead; emitting here would be emitting for a query already replaced.
    if (generation != _queryGeneration || isClosed) return;
    _emitFiltered(emit);
  }

  Future<void> _onSortChanged(ContentSortChanged event, Emitter<ContentState> emit) async {
    emit(state.copyWith(sortType: event.sortType));
    _emitFiltered(emit);
  }

  Future<void> _onFavoriteToggled(ContentFavoriteToggled event, Emitter<ContentState> emit) async {
    final playlist = _active;
    if (playlist == null) return;
    await _content.toggleFavorite(playlist, state.kind, event.id);
    _favoriteIds = await _content.favorites(playlist, state.kind);
    emit(state.copyWith(favorites: _favoriteIds.toSet()));
    _emitFiltered(emit);
  }

  Future<void> _onRefreshed(ContentRefreshed event, Emitter<ContentState> emit) async {
    final playlist = _active;
    if (playlist == null) return;
    emit(state.copyWith(clearError: true));
    try {
      await _content.sync(playlist);
    } catch (error) {
      // What was saved is still there, so the lists stay as they are.
      emit(state.copyWith(loading: false, error: withoutAddresses(error)));
    }
    // The new lists arrive as a [ContentCatalogueUpdated].
  }

  /// Picks up favourites/watched/continue-watching changes without touching the
  /// catalogue loaded in memory.
  Future<void> _onWatchStateReloaded(
      ContentWatchStateReloaded event, Emitter<ContentState> emit) async {
    final playlist = _active;
    if (playlist == null) return;
    _favoriteIds = await _content.favorites(playlist, state.kind);
    final watched = await _content.watched(playlist, state.kind);
    final progress = state.kind == ContentKind.live
        ? const <WatchProgress>[]
        : await _content.continueWatching(playlist, state.kind);
    emit(state.copyWith(
      favorites: _favoriteIds.toSet(),
      watched: watched.toSet(),
      progress: progress,
    ));
    _emitFiltered(emit);
  }

  Future<void> _onProgressSaved(ContentProgressSaved event, Emitter<ContentState> emit) async {
    final playlist = _active;
    if (playlist == null) return;
    await _content.saveProgress(playlist, event.progress);
    final progress = await _content.continueWatching(playlist, state.kind);
    emit(state.copyWith(progress: progress));
    _emitFiltered(emit);
  }
}
