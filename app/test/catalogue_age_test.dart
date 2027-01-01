import 'dart:async';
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

/// Opening the app uses the saved catalogue, and downloads a new one only when
/// that is missing or old. A local server counts what is actually asked for.
void main() {
  late Directory dir;
  late AppStorage storage;
  late PlaylistRepository playlists;
  late ContentRepository content;
  late HttpServer server;
  late Playlist playlist;
  late Box<dynamic> box;

  /// The `action` of every request, empty for the account one.
  late List<String> requests;
  late String status;
  String? failing;

  /// Holds back the answer to the last list while set.
  Completer<void>? gate;

  setUp(() async {
    requests = [];
    status = 'Active';
    failing = null;
    gate = null;
    dir = await Directory.systemTemp.createTemp('re_iptv_age');
    Hive.init(dir.path);
    storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
    playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
    content = ContentRepository(storage, playlists);

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final action = request.uri.queryParameters['action'] ?? '';
      requests.add(action);
      if (action == 'get_series') await gate?.future;
      if (action == failing) request.response.statusCode = 500;
      request.response.headers.contentType = ContentType.json;
      request.response.write(json.encode(switch (action) {
        '' => {
            'user_info': {'auth': 1, 'status': status},
          },
        'get_live_streams' => [
            {'stream_id': 10, 'name': 'New channel', 'category_id': '1'},
          ],
        _ => const <Object>[],
      }));
      await request.response.close();
    });
    playlist = Playlist(
      id: 'p1',
      name: 'One',
      url: 'http://127.0.0.1:${server.port}',
      username: 'user',
      password: 'pass',
    );
    await playlists.add(playlist);
    box = await storage.openContentBox(playlist.id);
    await storage.saveChannels(box, const [Channel(streamId: 1, name: 'Saved channel')]);
  });

  tearDown(() async {
    await server.close(force: true);
    await Hive.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  Future<void> savedAgo(Duration age) =>
      box.put(ContentKeys.updatedAt, DateTime.now().subtract(age).toIso8601String());

  Future<List<String>> names() async => [for (final c in await content.channels(playlist)) c.name];

  Future<PlaylistBloc> launch(bool Function(PlaylistState) until) async {
    final bloc = PlaylistBloc(playlists, content);
    addTearDown(bloc.close);
    final reached = bloc.stream.firstWhere(until).timeout(const Duration(seconds: 5));
    bloc.add(const PlaylistsStarted());
    await reached;
    return bloc;
  }

  test('a recent catalogue is used as it is, and the account still checked', () async {
    await savedAgo(const Duration(hours: 1));

    final bloc = await launch((s) => s.auth != null);

    expect(requests, ['']);
    expect(bloc.state.syncing, isFalse);
    expect(await names(), ['Saved channel']);
  });

  test('an old catalogue is replaced', () async {
    await savedAgo(catalogueMaxAge);

    await launch((s) => s.syncStage == 'ready' && !s.syncing);

    expect(await names(), ['New channel']);
    expect(requests.where((r) => r.isEmpty), hasLength(1), reason: 'the account is asked once');
    expect(await content.needsSync(playlist), isFalse);
  });

  test('a catalogue of unknown age, or from the future, is old', () async {
    expect(await content.needsSync(playlist), isTrue);
    await savedAgo(const Duration(days: -1));
    expect(await content.needsSync(playlist), isTrue);
  });

  test('a catalogue with nothing in it is asked for again', () async {
    await savedAgo(Duration.zero);
    await storage.saveChannels(box, const []);
    expect(await content.needsSync(playlist), isTrue);
  });

  test('an M3U playlist without its stream addresses is downloaded', () async {
    await savedAgo(Duration.zero);
    final m3u = Playlist(id: playlist.id, name: 'M3U', url: playlist.url, type: PlaylistType.m3u);
    expect(await content.needsSync(m3u), isTrue);
  });

  test('a refused account is reported even when nothing needs refreshing', () async {
    await savedAgo(Duration.zero);
    status = 'Expired';
    final bloc = await launch((s) => s.error != null);
    expect(bloc.state.error, contains('Expired'));
  });

  test('an unreachable provider is not a failed refresh when none was due', () async {
    await savedAgo(Duration.zero);
    failing = '';
    final bloc = await launch((s) => s.ready);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(requests, ['']);
    expect(bloc.state.error, isNull);
  });

  test('asking for a refresh downloads a recent catalogue too', () async {
    await savedAgo(Duration.zero);
    final bloc = await launch((s) => s.auth != null);
    final done = bloc.stream.firstWhere((s) => s.syncStage == 'ready' && !s.syncing);
    bloc.add(const PlaylistsSynced(force: true));
    await done.timeout(const Duration(seconds: 5));
    expect(await names(), ['New channel']);
  });

  test('a download that fails part-way leaves the saved catalogue whole', () async {
    failing = 'get_series';
    await expectLater(content.sync(playlist), throwsA(anything));
    expect(await names(), ['Saved channel']);
    expect(await content.needsSync(playlist), isTrue);
  });

  test('an open screen keeps its list during a refresh, then shows the new one', () async {
    gate = Completer<void>();
    final screen = ContentBloc(content, playlists);
    addTearDown(screen.close);
    final states = <ContentState>[];
    final syncing = content.sync(playlist);
    final shown = screen.stream.firstWhere((s) => s.channels.isNotEmpty);
    screen.add(const ContentStarted(ContentKind.live));
    expect((await shown).channels.single.name, 'Saved channel');

    screen.stream.listen(states.add);
    final replaced = screen.stream.firstWhere((s) => s.channels.single.name == 'New channel');
    gate!.complete();
    await syncing;
    await replaced.timeout(const Duration(seconds: 5));
    expect(states.any((s) => s.loading || s.channels.isEmpty), isFalse);
  });

  test('two refreshes at once share one download', () async {
    await Future.wait([content.sync(playlist), content.sync(playlist)]);
    expect(requests.where((r) => r == 'get_live_streams'), hasLength(1));
  });

  test('refreshing again and again does not grow the file', () async {
    await content.sync(playlist);
    final file = File(box.path!);
    final once = file.lengthSync();
    await content.sync(playlist);
    await content.sync(playlist);
    // The saved time is three characters shorter when it falls on a whole
    // millisecond. Anything left behind by a refresh is longer than that.
    expect(file.lengthSync(), closeTo(once, 3));
  });
}
