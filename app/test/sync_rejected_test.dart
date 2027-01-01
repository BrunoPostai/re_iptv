import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/content_bloc.dart';
import 'package:re_iptv/blocs/playlist_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';

/// A panel that turns an account away still answers `200 OK`, and what it sends
/// has no catalogue in it. Read as "this playlist is empty", that answer replaced
/// every saved channel, film and series with nothing. These tests talk to a real
/// local server so that the whole path from answer to store is covered.
void main() {
  late Directory dir;
  late AppStorage storage;
  late PlaylistRepository playlists;
  late ContentRepository content;
  late HttpServer server;
  late Playlist playlist;

  /// What the panel answers to the account request, and to everything else.
  late Object? account;
  late Object? catalogue;

  const active = {
    'user_info': {'auth': 1, 'status': 'Active'},
  };
  const rejected = {
    'user_info': {'auth': 0, 'status': 'Expired'},
  };

  setUp(() async {
    account = active;
    catalogue = const <Object>[];
    dir = await Directory.systemTemp.createTemp('re_iptv_sync');
    Hive.init(dir.path);
    storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
    playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
    content = ContentRepository(storage, playlists);

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final body = request.uri.queryParameters.containsKey('action') ? catalogue : account;
      request.response.headers.contentType = ContentType.json;
      request.response.write(json.encode(body));
      request.response.close();
    });
    playlist = Playlist(
      id: 'p1',
      name: 'One',
      url: 'http://127.0.0.1:${server.port}',
      username: 'user',
      password: 'pass',
    );
    await playlists.add(playlist);
    final box = await storage.openContentBox(playlist.id);
    await storage.saveChannels(box, const [Channel(streamId: 1, name: 'Saved channel')]);
    await storage.saveMovies(box, const [Movie(streamId: 2, name: 'Saved film')]);
    await storage.saveSeries(box, const [Series(seriesId: 3, name: 'Saved series')]);
  });

  tearDown(() async {
    await server.close(force: true);
    await Hive.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  Future<void> expectSavedCatalogue() async {
    expect((await content.channels(playlist)).map((e) => e.name), ['Saved channel']);
    expect((await content.movies(playlist)).map((e) => e.name), ['Saved film']);
    expect((await content.series(playlist)).map((e) => e.name), ['Saved series']);
  }

  test('an account the panel refuses keeps the saved catalogue', () async {
    account = rejected;
    catalogue = rejected;

    await expectLater(content.sync(playlist), throwsA(isA<SourceRejectedException>()));
    await expectSavedCatalogue();
  });

  test('an expired account that still authenticates keeps the saved catalogue', () async {
    // Some panels keep `auth: 1` for an expired account and answer every list
    // with an empty one.
    account = {
      'user_info': {'auth': 1, 'status': 'Expired'},
    };

    await expectLater(content.sync(playlist), throwsA(isA<SourceRejectedException>()));
    await expectSavedCatalogue();
  });

  test('an account refused after signing in keeps the saved catalogue', () async {
    catalogue = rejected;

    await expectLater(content.sync(playlist), throwsA(isA<SourceRejectedException>()));
    await expectSavedCatalogue();
  });

  test('a page that is not a catalogue keeps the saved one', () async {
    catalogue = '<html>Maintenance</html>';

    await expectLater(content.sync(playlist), throwsA(isA<SourceRejectedException>()));
    await expectSavedCatalogue();
  });

  test('an active account whose panel lists nothing is still believed', () async {
    await content.sync(playlist);

    expect(await content.channels(playlist), isEmpty);
    expect(await content.movies(playlist), isEmpty);
    expect(await content.series(playlist), isEmpty);
  });

  test('the playlist reports why it could not be refreshed', () async {
    account = rejected;
    final bloc = PlaylistBloc(playlists, content);
    addTearDown(bloc.close);
    final failed = bloc.stream.firstWhere((state) => state.syncStage == 'failed');
    bloc.add(const PlaylistsStarted());

    expect((await failed).error, contains('Expired'));
  });

  test('reloading a screen reports the refusal and keeps its list', () async {
    account = rejected;
    final bloc = ContentBloc(content, playlists);
    addTearDown(bloc.close);
    final loaded = bloc.stream.firstWhere((state) => !state.loading && state.channels.isNotEmpty);
    bloc.add(const ContentStarted(ContentKind.live));
    await loaded;

    final failed = bloc.stream
        .firstWhere((state) => state.error != null)
        .timeout(const Duration(seconds: 5));
    bloc.add(const ContentRefreshed());

    expect((await failed).error, contains('Expired'));
    expect(bloc.state.channels, hasLength(1));
  });

  test('a refresh lets go of series details fetched before it', () async {
    // They name the episodes there were then, and nothing else ever replaced them.
    final box = await storage.openContentBox(playlist.id);
    await box.put('series-info-3', '{}');

    await content.sync(playlist);

    expect(box.containsKey('series-info-3'), isFalse);
  });
}
