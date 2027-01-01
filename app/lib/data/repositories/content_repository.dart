import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' show log;

import 'package:hive/hive.dart';

import '../../core/constants.dart';
import '../models/models.dart';
import '../sources/playlist_source.dart';
import '../storage/app_storage.dart';
import 'playlist_repository.dart';

/// Loads, caches and queries playlist content.
class ContentRepository {
  ContentRepository(this._storage, this._playlists);

  final AppStorage _storage;
  final PlaylistRepository _playlists;

  Future<Box<dynamic>> _box(Playlist playlist) => _storage.openContentBox(playlist.id);

  /// The decoded catalogue, held for the playlist in use.
  ///
  /// Reading a catalogue back out of its box costs a JSON parse plus a model per
  /// entry in a background isolate, and then a copy of every object back onto the
  /// UI isolate. Without this, moving between Live, Films and Series paid that
  /// again every time — and so did every search, which reads all three kinds out
  /// in full. Only one playlist is kept: a large catalogue runs to tens of
  /// megabytes, and another playlist's can be read when the user switches to it.
  final Map<String, _Catalogue> _catalogues = {};

  _Catalogue _catalogueFor(Playlist playlist) {
    final cached = _catalogues[playlist.id];
    if (cached != null) return cached;
    _catalogues.clear();
    return _catalogues[playlist.id] = _Catalogue();
  }

  static ContentKindKey kindKey(ContentKind kind) => switch (kind) {
        ContentKind.live => ContentKindKey.live,
        ContentKind.movie => ContentKindKey.movie,
        ContentKind.series => ContentKindKey.series,
      };

  static String favoriteKey(ContentKind kind) => switch (kind) {
        ContentKind.live => ContentKeys.favoriteChannels,
        ContentKind.movie => ContentKeys.favoriteMovies,
        ContentKind.series => ContentKeys.favoriteSeries,
      };

  static String watchedKey(ContentKind kind) => switch (kind) {
        ContentKind.live => ContentKeys.watchedChannels,
        ContentKind.movie => ContentKeys.watchedMovies,
        ContentKind.series => ContentKeys.watchedSeries,
      };

  // ------------------------------------------------------------------- load

  Future<List<Category>> categories(Playlist playlist, ContentKind kind) async {
    final catalogue = _catalogueFor(playlist);
    final cached = catalogue.categories[kind];
    if (cached != null) return cached;
    final box = await _box(playlist);
    final loaded = await _storage.categories(box, kindKey(kind));
    return catalogue.categories[kind] = UnmodifiableListView(loaded);
  }

  Future<List<Channel>> channels(Playlist playlist) async {
    final catalogue = _catalogueFor(playlist);
    final cached = catalogue.channels;
    if (cached != null) return cached;
    final box = await _box(playlist);
    final (loaded, _) = await (_storage.channels(box), _ensureAddresses(playlist)).wait;
    return catalogue.channels = UnmodifiableListView(loaded);
  }

  Future<List<Movie>> movies(Playlist playlist) async {
    final catalogue = _catalogueFor(playlist);
    final cached = catalogue.movies;
    if (cached != null) return cached;
    final box = await _box(playlist);
    final (loaded, _) = await (_storage.movies(box), _ensureAddresses(playlist)).wait;
    return catalogue.movies = UnmodifiableListView(loaded);
  }

  Future<List<Series>> series(Playlist playlist) async {
    final catalogue = _catalogueFor(playlist);
    final cached = catalogue.series;
    if (cached != null) return cached;
    final box = await _box(playlist);
    final (loaded, _) = await (_storage.series(box), _ensureAddresses(playlist)).wait;
    return catalogue.series = UnmodifiableListView(loaded);
  }

  final StreamController<String> _updates = StreamController.broadcast();

  /// The id of each playlist whose catalogue has just been replaced, for screens
  /// showing the one before it.
  Stream<String> get updates => _updates.stream;

  /// When the saved catalogue of [playlist] was downloaded, if that is known.
  Future<DateTime?> lastSync(Playlist playlist) async {
    final raw = (await _box(playlist)).get(ContentKeys.updatedAt);
    return raw is String ? DateTime.tryParse(raw) : null;
  }

  /// Whether the saved catalogue of [playlist] has to be downloaded again before
  /// it can be relied on: there is none, or it is older than [catalogueMaxAge].
  Future<bool> needsSync(Playlist playlist) async {
    final box = await _box(playlist);
    // An empty list is as likely to be a panel having a bad day as a playlist with
    // nothing in it, so an entirely empty catalogue is asked for again.
    final empty = [ContentKeys.channels, ContentKeys.movies, ContentKeys.series]
        .every((key) => const [null, '', '[]'].contains(box.get(key)));
    if (empty) return true;
    final updatedAt = await lastSync(playlist);
    if (updatedAt == null) return true;
    final age = DateTime.now().difference(updatedAt);
    // Negative when the clock has been put back since, which says nothing of how
    // old the catalogue is.
    if (age.isNegative || age >= catalogueMaxAge) return true;
    return !await _ensureAddresses(playlist);
  }

  /// Saved addresses being opened, by the source they are for.
  final Map<M3uSource, Future<bool>> _restores = {};

  /// Makes sure that what is in the saved catalogue of [playlist] can be played.
  ///
  /// The stream addresses of an M3U playlist are only in its file, so they are saved
  /// next to the catalogue and handed to the source here. False when there are none
  /// to be had, and the file has to be downloaded.
  Future<bool> _ensureAddresses(Playlist playlist) async {
    if (playlist.type == PlaylistType.xc) return true;
    final source = _playlists.sourceFor(playlist);
    if (source is! M3uSource) return false;
    if (source.isLoaded) return true;
    return _restores[source] ??= _restoreAddresses(playlist, source).whenComplete(() {
      // In a block: a future returned from here would be waited for, and it is this one.
      _restores.remove(source);
    });
  }

  Future<bool> _restoreAddresses(Playlist playlist, M3uSource source) async {
    final saved = await _storage.addresses(await _box(playlist));
    if (saved == null) return source.isLoaded;
    try {
      source.restore(saved);
    } catch (error) {
      log('The saved addresses could not be used (${error.runtimeType})');
    }
    return source.isLoaded;
  }

  /// Downloads under way, by playlist id.
  final Map<String, Future<void>> _syncs = {};

  /// Pulls the full catalogue from the source and stores it.
  ///
  /// The saved catalogue stays readable until all of the new one has arrived, and
  /// is left alone if any of it does not. Throws [SourceRejectedException] when the
  /// provider answers but turns the account away. [auth] is the provider's answer
  /// when the caller has just asked for it.
  ///
  /// A call made while the same playlist is already downloading waits for that
  /// download rather than starting another.
  Future<void> sync(
    Playlist playlist, {
    PlaylistAuth? auth,
    void Function(String stage, double progress)? onProgress,
  }) {
    final running = _syncs[playlist.id];
    if (running != null) return running;
    late final Future<void> started;
    started = _sync(playlist, auth, onProgress).whenComplete(() {
      if (identical(_syncs[playlist.id], started)) _syncs.remove(playlist.id);
    });
    return _syncs[playlist.id] = started;
  }

  Future<void> _sync(
    Playlist playlist,
    PlaylistAuth? auth,
    void Function(String stage, double progress)? onProgress,
  ) async {
    try {
      _playlists.requireLogin(playlist);
      final source = _playlists.sourceFor(playlist);
      final box = await _box(playlist);
      onProgress?.call('authenticating', 0.05);
      // A refused account has an empty catalogue, which would replace the saved one.
      final rejection = (auth ?? await source.authenticate()).rejection;
      if (rejection != null) throw SourceRejectedException(rejection);

      onProgress?.call('live', 0.15);
      final liveCategories = await source.categories(ContentKind.live);
      final channelList = await source.channels();

      onProgress?.call('movies', 0.45);
      final movieCategories = await source.categories(ContentKind.movie);
      final movieList = await source.movies();

      onProgress?.call('series', 0.75);
      final seriesCategories = await source.categories(ContentKind.series);
      final seriesList = await source.series();

      // Each was kept since the series was first opened: refetched on the next
      // visit, or episodes added since would never show.
      await _storage.deleteKeys(box, _storage.keysStartingWith(box, 'series-info-'));
      final now = DateTime.now();
      await _storage.saveCatalogue(
        box,
        categories: {
          ContentKindKey.live: liveCategories,
          ContentKindKey.movie: movieCategories,
          ContentKindKey.series: seriesCategories,
        },
        channels: channelList,
        movies: movieList,
        series: seriesList,
        updatedAt: now,
        addresses: source is M3uSource ? source.toSaved() : null,
      );
      await _storage.writeSetting(StoreKeys.contentUpdateDate, now.toIso8601String());
    } finally {
      // After the write, so that nothing read while it was under way is kept.
      _catalogues.remove(playlist.id);
    }
    _updates.add(playlist.id);
    onProgress?.call('ready', 1);
  }

  Future<SeriesInfo> seriesInfo(Playlist playlist, int seriesId) async {
    final cached = await _cachedSeriesInfo(playlist, seriesId);
    if (cached != null) return cached;
    await _ensureAddresses(playlist);
    final info = await _playlists.sourceFor(playlist).seriesInfo(seriesId);
    final box = await _box(playlist);
    await box.put('series-info-$seriesId', json.encode({
      'series': info.series.toJson(),
      'seasons': info.seasons,
      'episodes': {
        for (final e in info.episodes.entries) '${e.key}': e.value.map((x) => x.toJson()).toList(),
      },
    }));
    return info;
  }

  Future<SeriesInfo?> _cachedSeriesInfo(Playlist playlist, int seriesId) async {
    final box = await _box(playlist);
    final raw = box.get('series-info-$seriesId');
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = Map<String, dynamic>.from(json.decode(raw) as Map);
      final episodesRaw = Map<String, dynamic>.from((decoded['episodes'] as Map?) ?? const {});
      return SeriesInfo(
        series: Series.fromJson(Map<String, dynamic>.from(decoded['series'] as Map)),
        seasons: ((decoded['seasons'] as List?) ?? const []).map((e) => e as int).toList(),
        episodes: {
          for (final e in episodesRaw.entries)
            int.parse(e.key): (e.value as List)
                .whereType<Map>()
                .map((x) => Episode.fromJson(Map<String, dynamic>.from(x), season: int.parse(e.key)))
                .toList(),
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<Movie> movieInfo(Playlist playlist, Movie movie) async {
    try {
      return await _playlists.sourceFor(playlist).movieInfo(movie.streamId);
    } catch (_) {
      return movie;
    }
  }

  /// Programme guide for one channel, kept for the day it was fetched for.
  ///
  /// Every channel switch used to cost a request to the panel — the slowest part
  /// of picking a channel, asking again for the same day's listings. A channel is
  /// fetched once per day now: repeats are answered from memory, and two lookups
  /// of one channel at the same time share a single request.
  ///
  /// The day's listings are also written to the playlist's content box, so they
  /// are still there after a restart instead of every channel costing a request
  /// again. What is stored and what is held are the same channels
  /// ([epgCacheLimit]), and an entry is dropped once the day it belongs to has
  /// passed.
  Future<List<EpgProgram>> shortEpg(Playlist playlist, int streamId) {
    final catalogue = _catalogueFor(playlist);
    final cached = catalogue.epg[streamId];
    if (cached != null && cached.isCurrent) return Future.value(cached.programs);
    final pending = catalogue.epgPending[streamId];
    if (pending != null) return pending;
    final request = _loadEpg(playlist, streamId);
    catalogue.epgPending[streamId] = request;
    return request.whenComplete(() => catalogue.epgPending.remove(streamId));
  }

  /// A channel's guide: from memory, else from the store, else from the panel.
  Future<List<EpgProgram>> _loadEpg(Playlist playlist, int streamId) async {
    final box = await _box(playlist);
    final stored = await _storedEpg(box, _catalogueFor(playlist), streamId);
    if (stored.isNotEmpty) {
      _remember(_catalogueFor(playlist), streamId, stored);
      return stored;
    }
    return _fetchEpg(playlist, box, streamId);
  }

  /// The guide stored for [streamId], or empty when there is none to read.
  ///
  /// The store is an optimisation — a guide that is not in it is fetched instead —
  /// so a box that cannot be read is not a failure, and finding out that a day has
  /// passed is part of looking.
  Future<List<EpgProgram>> _storedEpg(
    Box<dynamic> box,
    _Catalogue catalogue,
    int streamId,
  ) async {
    try {
      await _pruneEpg(box, catalogue);
      return _storage.epgPrograms(box, _epgKey(streamId));
    } catch (_) {
      return const [];
    }
  }

  Future<List<EpgProgram>> _fetchEpg(Playlist playlist, Box<dynamic> box, int streamId) async {
    var programs = const <EpgProgram>[];
    try {
      programs = await _playlists.sourceFor(playlist).shortEpg(streamId);
    } catch (_) {
      // A channel whose panel will not answer still plays; the guide is a nicety.
    }
    final dropped = _remember(_catalogueFor(playlist), streamId, programs);
    await _persistEpg(box, streamId, programs, dropped);
    return programs;
  }

  /// Writes what was fetched, and lets go of what the cache let go of.
  ///
  /// Best-effort, like every visit to the store: a box closed under this — its
  /// playlist deleted while the request was in flight — must not turn into a guide
  /// that never arrives. An empty answer is retried rather than remembered, so
  /// there is nothing to write for one.
  Future<void> _persistEpg(
    Box<dynamic> box,
    int streamId,
    List<EpgProgram> programs,
    int? dropped,
  ) async {
    try {
      if (programs.isNotEmpty) {
        await _storage.saveEpgPrograms(box, _epgKey(streamId), programs);
      }
      // What memory has let go of, the store lets go of too; see [epgCacheLimit].
      if (dropped != null) await _storage.deleteKeys(box, [_epgKey(dropped)]);
    } catch (_) {}
  }

  /// Puts [programs] in the session cache, dropping the channel that has gone
  /// longest without being asked for.
  ///
  /// Returns the channel that was dropped, if the cache was full.
  int? _remember(_Catalogue catalogue, int streamId, List<EpgProgram> programs) {
    final cache = catalogue.epg;
    // Re-inserted so that the oldest entry is the one dropped when the cache is
    // full, rather than whichever channel was looked at first.
    cache
      ..remove(streamId)
      ..[streamId] = _EpgListings(programs);
    if (cache.length <= epgCacheLimit) return null;
    final evicted = cache.keys.first;
    cache.remove(evicted);
    return evicted;
  }

  /// Drops stored guide listings from a day that has passed.
  ///
  /// The day is part of the key, so this is a scan of keys and nothing else: no
  /// entry has to be read or parsed to know it is stale. It runs once per session,
  /// the first time the guide is looked at, which is the moment the store starts
  /// to matter.
  Future<void> _pruneEpg(Box<dynamic> box, _Catalogue catalogue) async {
    if (catalogue.epgPruned) return;
    catalogue.epgPruned = true;
    final stale = _storage
        .keysStartingWith(box, '${ContentKeys.epg}-')
        .where((key) => !key.startsWith(_epgKeyPrefix))
        .toList();
    if (stale.isNotEmpty) await _storage.deleteKeys(box, stale);
  }

  /// Where one channel's guide is stored: the day it was fetched for and the
  /// channel, so that a day's entries can be dropped without reading them.
  static String _epgKey(int streamId) => '$_epgKeyPrefix$streamId';

  /// Today, as it appears in a stored guide's key.
  ///
  /// Read on each use rather than fixed: an app left running across midnight has
  /// to file the new day's listings under the new day.
  static String get _epgKeyPrefix {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${ContentKeys.epg}-${now.year}-$month-$day-';
  }

  // -------------------------------------------------------------- watch state

  Future<List<String>> favorites(Playlist playlist, ContentKind kind) async =>
      _storage.idList(await _box(playlist), favoriteKey(kind));

  Future<bool> isFavorite(Playlist playlist, ContentKind kind, int id) async =>
      (await favorites(playlist, kind)).contains('$id');

  Future<bool> toggleFavorite(Playlist playlist, ContentKind kind, int id) async {
    final box = await _box(playlist);
    final ids = _storage.idList(box, favoriteKey(kind)).toList();
    final value = '$id';
    final added = !ids.remove(value);
    if (added) ids.add(value);
    await _storage.saveIdList(box, favoriteKey(kind), ids);
    return added;
  }

  /// Which list a watched item belongs in, and under which id.
  ///
  /// An episode is watched as part of its series, so it marks the series under
  /// the series id — not a film of its own under the episode's id, which lit a
  /// watched check on a poster that was never played.
  static (ContentKind kind, int id) watchedEntry(String kind, int streamId, int parentId) =>
      switch (kind) {
        'episode' => (ContentKind.series, parentId),
        'live' => (ContentKind.live, streamId),
        _ => (ContentKind.movie, streamId),
      };

  /// The id an episode's resume position is filed and looked up under.
  ///
  /// Both halves come from the item the player opened — the series it belongs to
  /// and the stream id it was played by (`Episode.streamId`) — so the series page
  /// has to derive it the same way. Building it from the provider's raw episode id
  /// instead looked identical for every panel that numbers its episodes plainly,
  /// and found nothing at all for the ones that do not.
  static String episodeProgressId(int seriesId, int streamId) => '$seriesId:$streamId';

  Future<List<String>> watched(Playlist playlist, ContentKind kind) async =>
      _storage.idList(await _box(playlist), watchedKey(kind));

  Future<void> markWatched(Playlist playlist, ContentKind kind, int id) async {
    final box = await _box(playlist);
    final ids = _storage.idList(box, watchedKey(kind)).toList();
    final value = '$id';
    ids.remove(value);
    ids.insert(0, value);
    await _storage.saveIdList(box, watchedKey(kind), ids.take(_watchedLimit).toList());
  }

  Future<List<WatchProgress>> continueWatching(Playlist playlist, ContentKind kind) async {
    final box = await _box(playlist);
    final key = kind == ContentKind.series ? ContentKeys.continueSeries : ContentKeys.continueMovies;
    final list = _storage.progressList(box, key).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  /// Which list a resume entry belongs in: an episode is watched as part of its
  /// series, not alongside the films.
  static String progressKey(String kind) =>
      kind == 'episode' ? ContentKeys.continueSeries : ContentKeys.continueMovies;

  Future<void> saveProgress(Playlist playlist, WatchProgress progress) async {
    if (!progress.isResumable) return;
    final box = await _box(playlist);
    final key = progressKey(progress.kind);
    final list = _storage.progressList(box, key).toList()
      ..removeWhere((e) => e.id == progress.id)
      ..insert(0, progress);
    await _storage.saveProgressList(box, key, list.take(_progressLimit).toList());
  }

  /// Drops one resume entry and leaves the rest of the list alone, so that an
  /// item watched to the end starts over instead of resuming on its last minute.
  Future<void> clearProgress(Playlist playlist, WatchProgress progress) async {
    if (!progress.isResumable) return;
    final box = await _box(playlist);
    final key = progressKey(progress.kind);
    final list = _storage.progressList(box, key).toList()
      ..removeWhere((e) => e.id == progress.id);
    await _storage.saveProgressList(box, key, list);
  }

  Future<void> clearWatchLists(Playlist playlist) async {
    final box = await _box(playlist);
    for (final key in [
      ContentKeys.watchedChannels,
      ContentKeys.watchedMovies,
      ContentKeys.watchedSeries,
      ContentKeys.continueMovies,
      ContentKeys.continueSeries,
    ]) {
      await box.delete(key);
    }
  }

  /// Drops what can be downloaded again — catalogue, series details, guide — and
  /// keeps what the viewer made: favourites, watched marks and resume positions.
  Future<void> clearCatalogue(Playlist playlist) async {
    // A download that has already stored its catalogue is about to lose it, so the
    // next one must not settle for waiting on it.
    _syncs.remove(playlist.id);
    _catalogues.remove(playlist.id);
    final box = await _box(playlist);
    await box.deleteAll(box.keys.where((key) => !_viewerKeys.contains(key)).toList());
  }

  /// What the viewer made of [playlist], in the form a backup carries it.
  Future<Map<String, dynamic>> viewerState(Playlist playlist) async {
    final box = await _box(playlist);
    return {
      for (final key in _idListKeys) key: _storage.idList(box, key),
      for (final key in _progressKeys)
        key: [for (final e in _storage.progressList(box, key)) e.toJson()],
    };
  }

  /// Adds [state], made by [viewerState], to what is already here. Nothing here is
  /// removed, and of two resume positions for one item the later one is kept.
  Future<void> mergeViewerState(Playlist playlist, Map<String, dynamic> state) async {
    final box = await _box(playlist);
    for (final key in _idListKeys) {
      final incoming = state[key];
      if (incoming is! List) continue;
      final ids = {..._storage.idList(box, key), for (final id in incoming) '$id'};
      final favourites = _favoriteKeys.contains(key);
      await _storage.saveIdList(box, key, [...favourites ? ids : ids.take(_watchedLimit)]);
    }
    for (final key in _progressKeys) {
      final incoming = state[key];
      if (incoming is! List) continue;
      final latest = {for (final e in _storage.progressList(box, key)) e.id: e};
      for (final raw in incoming.whereType<Map>()) {
        final entry = WatchProgress.fromJson(Map<String, dynamic>.from(raw));
        if (!entry.isResumable) continue;
        final here = latest[entry.id];
        if (here == null || entry.updatedAt.isAfter(here.updatedAt)) latest[entry.id] = entry;
      }
      final list = latest.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      await _storage.saveProgressList(box, key, list.take(_progressLimit).toList());
    }
    // The catalogue is the same, but the screens showing it mark these in it.
    _updates.add(playlist.id);
  }

  /// How many watched marks and resume positions are kept of each kind.
  static const _watchedLimit = 100;
  static const _progressLimit = 50;

  static const _favoriteKeys = {
    ContentKeys.favoriteChannels,
    ContentKeys.favoriteMovies,
    ContentKeys.favoriteSeries,
  };
  static const _idListKeys = {
    ..._favoriteKeys,
    ContentKeys.watchedChannels,
    ContentKeys.watchedMovies,
    ContentKeys.watchedSeries,
  };
  static const _progressKeys = {ContentKeys.continueMovies, ContentKeys.continueSeries};

  static const _viewerKeys = {..._idListKeys, ..._progressKeys};

  /// Removes configuration, cached content and watch state for one playlist.
  Future<void> clearPlaylistCache(Playlist playlist) async {
    _catalogues.remove(playlist.id);
    final box = await _box(playlist);
    await box.clear();
  }

  /// Removes every cached box and the global settings box.
  Future<void> clearEverything() async {
    _catalogues.clear();
    await _storage.clearAll();
  }

  // ------------------------------------------------------------------ search

  Future<List<Channel>> searchChannels(Playlist playlist, String query) async {
    final q = query.toLowerCase();
    final all = await channels(playlist);
    return all.where((c) => c.name.toLowerCase().contains(q)).take(300).toList();
  }

  Future<List<Movie>> searchMovies(Playlist playlist, String query) async {
    final q = query.toLowerCase();
    final all = await movies(playlist);
    return all.where((m) => m.name.toLowerCase().contains(q)).take(300).toList();
  }

  Future<List<Series>> searchSeries(Playlist playlist, String query) async {
    final q = query.toLowerCase();
    final all = await series(playlist);
    return all.where((s) => s.name.toLowerCase().contains(q)).take(300).toList();
  }
}

/// One playlist's decoded content, filled in as each kind is asked for.
///
/// These lists go straight out to callers, so they are wrapped unmodifiable: code
/// that sorted or trimmed one in place would otherwise corrupt the cache for every
/// later read, and would do it silently.
class _Catalogue {
  final Map<ContentKind, List<Category>> categories = {};
  List<Channel>? channels;
  List<Movie>? movies;
  List<Series>? series;

  /// Guide listings per channel, and the requests still in flight, so that two
  /// selections of one channel make a single request.
  final Map<int, _EpgListings> epg = {};
  final Map<int, Future<List<EpgProgram>>> epgPending = {};

  /// Whether the store has been swept of other days' guide listings this session.
  bool epgPruned = false;
}

/// One channel's guide listings, and when the panel answered with them.
class _EpgListings {
  _EpgListings(this.programs) : fetchedAt = DateTime.now();

  final List<EpgProgram> programs;
  final DateTime fetchedAt;

  /// The day's listings do not change once fetched, so they are kept until the
  /// day does. An empty answer is not held for nearly as long: it is as likely to
  /// be a request that failed as a channel with no guide at all.
  bool get isCurrent {
    final now = DateTime.now();
    if (programs.isEmpty && now.difference(fetchedAt) >= epgEmptyRetry) return false;
    return fetchedAt.year == now.year && fetchedAt.month == now.month && fetchedAt.day == now.day;
  }
}
