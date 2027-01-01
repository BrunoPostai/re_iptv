import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/content_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';

/// Favorites and Continue Watching are not the provider's categories: what is in
/// them is decided by the item's own id, not by the category it is filed under.
/// Compared with the category id they matched nothing, and opened empty beside a
/// count that said otherwise.
void main() {
  const playlist =
      Playlist(id: 'p1', name: 'One', url: 'http://playlist.invalid', type: PlaylistType.m3u);

  late Directory dir;
  late AppStorage storage;
  late ContentRepository content;
  late ContentBloc bloc;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('re_iptv_categories');
    Hive.init(dir.path);
    storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
    await storage.savePlaylists(const [playlist]);
    await storage.setRecentPlaylistId(playlist.id);
    final box = await storage.openContentBox(playlist.id);
    await storage.saveChannels(box, const [
      Channel(streamId: 1, name: 'News', categoryId: '5'),
      Channel(streamId: 2, name: 'Sport', categoryId: '5'),
      Channel(streamId: 3, name: 'Music', categoryId: '6'),
    ]);
    await storage.saveMovies(box, const [
      Movie(streamId: 1, name: 'Alpha', categoryId: '5'),
      Movie(streamId: 2, name: 'Beta', categoryId: '5'),
      Movie(streamId: 3, name: 'Gamma', categoryId: '6'),
    ]);
    await storage.saveSeries(box, const [
      Series(seriesId: 1, name: 'First', categoryId: '5'),
      Series(seriesId: 2, name: 'Second', categoryId: '5'),
      Series(seriesId: 3, name: 'Third', categoryId: '6'),
    ]);

    final playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
    content = ContentRepository(storage, playlists);
    bloc = ContentBloc(content, playlists);
  });

  tearDown(() async {
    await bloc.close();
    await Hive.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  Future<void> watch(String kind, String id, int day, {int parentId = 0}) => content.saveProgress(
        playlist,
        WatchProgress(
          id: id,
          kind: kind,
          title: id,
          position: const Duration(minutes: 5),
          duration: const Duration(minutes: 50),
          updatedAt: DateTime(2026, 1, day),
          parentId: parentId,
        ),
      );

  Future<void> open(ContentKind kind, String category) async {
    final ready = bloc.stream.firstWhere((state) => !state.loading && state.rows.isNotEmpty);
    bloc.add(ContentStarted(kind));
    await ready;
    bloc.add(ContentCategorySelected(category));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  List<String> shown() => [
        ...bloc.state.channels.map((c) => c.name),
        ...bloc.state.movies.map((m) => m.name),
        ...bloc.state.series.map((s) => s.name),
      ];

  int count(String category) => bloc.state.rows.firstWhere((row) => row.id == category).count;

  const favorites = ContentState.favoritesCategoryId;
  const continued = ContentState.continueCategoryId;

  for (final (kind, name) in [
    (ContentKind.live, 'Sport'),
    (ContentKind.movie, 'Beta'),
    (ContentKind.series, 'Second'),
  ]) {
    test('Favorites lists the favourites of ${kind.key}', () async {
      await content.toggleFavorite(playlist, kind, 2);
      await open(kind, favorites);

      expect(shown(), [name]);
      expect(count(favorites), 1);
    });
  }

  test('an item that stops being a favourite leaves the open list', () async {
    await content.toggleFavorite(playlist, ContentKind.movie, 2);
    await open(ContentKind.movie, favorites);

    bloc.add(const ContentFavoriteToggled(2));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(shown(), isEmpty);
    expect(count(favorites), 0);
  });

  test('Continue Watching lists the started films, latest first', () async {
    await watch('movie', '1', 1);
    await watch('movie', '3', 2);
    await open(ContentKind.movie, continued);

    expect(shown(), ['Gamma', 'Alpha']);
    expect(count(continued), 2);
  });

  test('Continue Watching lists a series once however many episodes were started', () async {
    await watch('episode', '1:10', 1, parentId: 1);
    await watch('episode', '3:30', 2, parentId: 3);
    await watch('episode', '1:11', 3, parentId: 1);
    await open(ContentKind.series, continued);

    expect(shown(), ['First', 'Third']);
    expect(count(continued), 2);
  });

  test('Recently Viewed lists the channels that were watched, latest first', () async {
    await content.markWatched(playlist, ContentKind.live, 1);
    await content.markWatched(playlist, ContentKind.live, 3);
    await open(ContentKind.live, continued);

    expect(shown(), ['Music', 'News']);
    expect(count(continued), 2);
  });

  test('the counts leave out what the provider no longer lists', () async {
    await content.toggleFavorite(playlist, ContentKind.movie, 99);
    await watch('movie', '98', 1);
    await open(ContentKind.movie, favorites);

    expect(count(favorites), 0);
    expect(count(continued), 0);
  });

  test("a provider's own category still lists what is filed under it", () async {
    await open(ContentKind.movie, '5');

    expect(shown(), ['Alpha', 'Beta']);
  });
}
