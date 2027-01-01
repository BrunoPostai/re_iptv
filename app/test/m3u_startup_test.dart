import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/playlist_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';
import 'package:re_iptv/data/storage/secret_protector.dart';

/// Stands in for the operating system's key, and refuses what another key sealed.
class _FakeProtector implements SecretProtector {
  _FakeProtector({this.key = 7});

  final int key;
  bool refuses = false;

  @override
  Future<Uint8List> protect(Uint8List plain) async {
    if (refuses) throw const OSError('no key today');
    return Uint8List.fromList([key, for (final b in plain) b ^ 0x5a]);
  }

  @override
  Future<Uint8List> unprotect(Uint8List sealed) async {
    if (refuses || sealed.first != key) throw const OSError('wrong key');
    return Uint8List.fromList([for (final b in sealed.skip(1)) b ^ 0x5a]);
  }
}

/// An M3U playlist opens from what was saved, as an Xtream one does, although its
/// stream addresses are only in the file. Every launch here starts from the files of
/// the one before, and a local server counts the downloads.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding answers every request with a 400 otherwise.
  HttpOverrides.global = null;

  const body = '''
#EXTM3U
#EXTINF:-1 group-title="News",News One
http://tv.example/live/bruno-user/hunter2-secret/1.ts
#EXTINF:-1 group-title="Films",A Film
http://tv.example/movie/bruno-user/hunter2-secret/2.mp4
#EXTINF:-1 group-title="Shows",A Show S01E02
http://tv.example/series/bruno-user/hunter2-secret/4.mkv
#EXTINF:-1 group-title="Shows",A Show S01E01
http://tv.example/series/bruno-user/hunter2-secret/3.mkv
''';

  late Directory support;
  late _FakeProtector protector;
  late HttpServer server;
  late Playlist playlist;
  late int downloads;
  late bool offline;

  late AppStorage storage;
  late PlaylistRepository playlists;
  late ContentRepository content;

  /// Starts the app's data layer afresh, the way a launch does.
  Future<void> launch([SecretProtector? using]) async {
    await Hive.close();
    storage = AppStorage(protector: using ?? protector);
    await storage.init();
    playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
    content = ContentRepository(storage, playlists);
  }

  /// As [launch], with the start of the app on top, until it has settled.
  Future<PlaylistState> open() async {
    await launch();
    final bloc = PlaylistBloc(playlists, content);
    addTearDown(bloc.close);
    bloc.add(const PlaylistsStarted());
    await bloc.stream.firstWhere((s) => s.ready).timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (bloc.state.syncing) {
      await bloc.stream.firstWhere((s) => !s.syncing).timeout(const Duration(seconds: 5));
    }
    return bloc.state;
  }

  Future<void> savedAgo(Duration age) async => (await storage.openContentBox(playlist.id))
      .put(ContentKeys.updatedAt, DateTime.now().subtract(age).toIso8601String());

  PlaylistSource source() => playlists.sourceFor(playlist);

  setUp(() async {
    downloads = 0;
    offline = false;
    protector = _FakeProtector();
    support = await Directory.systemTemp.createTemp('re_iptv_m3u');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => support.path,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      downloads++;
      if (offline) request.response.statusCode = 500;
      request.response.write(body);
      await request.response.close();
    });
    playlist = Playlist(
      id: 'p1',
      name: 'List',
      url: 'http://127.0.0.1:${server.port}/list.m3u',
      type: PlaylistType.m3u,
    );
    await launch();
    await playlists.add(playlist);
    await content.sync(playlist);
    downloads = 0;
  });

  tearDown(() async {
    await server.close(force: true);
    await Hive.close();
    if (support.existsSync()) await support.delete(recursive: true);
  });

  test('a recent catalogue opens without downloading anything', () async {
    final state = await open();

    expect(downloads, 0);
    expect(state.error, isNull);
    expect((await content.channels(playlist)).single.name, 'News One');
  });

  test('everything in the saved catalogue can be played', () async {
    await launch();

    final channel = (await content.channels(playlist)).single;
    expect(source().liveUrl(channel), 'http://tv.example/live/bruno-user/hunter2-secret/1.ts');
    final movie = (await content.movies(playlist)).single;
    expect(source().movieUrl(movie), 'http://tv.example/movie/bruno-user/hunter2-secret/2.mp4');
    expect((await content.movieInfo(playlist, movie)).name, 'A Film');
    final series = (await content.series(playlist)).single;
    final info = await content.seriesInfo(playlist, series.seriesId);
    expect(info.series.name, 'A Show');
    expect(info.seasons, [1]);
    expect([for (final e in info.episodes[1]!) source().episodeUrl(e)], [
      'http://tv.example/series/bruno-user/hunter2-secret/3.mkv',
      'http://tv.example/series/bruno-user/hunter2-secret/4.mkv',
    ]);
    expect(downloads, 0);
  });

  test('an old catalogue is downloaded again, once', () async {
    await savedAgo(catalogueMaxAge);

    await open();

    expect(downloads, 1);
    expect(await content.needsSync(playlist), isFalse);
  });

  test('an old catalogue still plays when the download fails', () async {
    await savedAgo(catalogueMaxAge);
    offline = true;

    final state = await open();

    expect(state.error, isNotNull);
    expect(source().liveUrl((await content.channels(playlist)).single), endsWith('/1.ts'));
  });

  test('a catalogue saved by an older version is downloaded once more', () async {
    await (await storage.openContentBox(playlist.id)).delete(ContentKeys.addresses);

    await open();
    expect(downloads, 1);
    await open();
    expect(downloads, 1);
  });

  test('no address or login is readable in the files', () async {
    await Hive.close();

    for (final file in support.listSync(recursive: true).whereType<File>()) {
      final text = latin1.decode(file.readAsBytesSync());
      for (final secret in ['tv.example', 'bruno-user', 'hunter2-secret']) {
        expect(text, isNot(contains(secret)), reason: file.path);
      }
    }
  });

  test('addresses this device cannot open are downloaded again', () async {
    await launch(_FakeProtector(key: 9));
    expect(await content.needsSync(playlist), isTrue);
  });

  test('addresses that cannot be encrypted are not saved', () async {
    protector.refuses = true;
    await content.sync(playlist);
    protector.refuses = false;

    await launch();

    final box = await storage.openContentBox(playlist.id);
    expect(box.get(ContentKeys.addresses), isNull, reason: 'those of the old catalogue neither');
    expect(await content.needsSync(playlist), isTrue);
  });
}
