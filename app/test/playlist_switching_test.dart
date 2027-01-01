import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/playlist_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/storage/app_storage.dart';

/// What the app goes on using after a playlist, or a setting its streams are built
/// from, has changed.
void main() {
  // Nothing listens on this port, so every refresh fails at once.
  const first = Playlist(id: 'a', name: 'A', url: 'http://127.0.0.1:1', username: 'u', password: 'p');
  const second = Playlist(id: 'b', name: 'B', url: 'http://127.0.0.1:1', username: 'u', password: 'p');

  late Directory dir;
  late AppStorage storage;
  late PlaylistRepository playlists;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('re_iptv_switching');
    Hive.init(dir.path);
    storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
    playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
  });

  tearDown(() async {
    await Hive.close();
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  test('a new stream format is used by the next stream', () async {
    const channel = Channel(streamId: 1, name: 'News');
    expect(playlists.sourceFor(first).liveUrl(channel), endsWith('.ts'));

    await storage.writeSetting(StoreKeys.streamFormat, 'm3u8');

    expect(playlists.sourceFor(first).liveUrl(channel), endsWith('.m3u8'));
  });

  test('an unchanged format keeps the source it has', () {
    expect(playlists.sourceFor(first), same(playlists.sourceFor(first)));
  });

  group('removing', () {
    late PlaylistBloc bloc;

    Future<void> start(List<Playlist> list) async {
      for (final playlist in list) {
        await playlists.add(playlist);
      }
      bloc = PlaylistBloc(playlists, ContentRepository(storage, playlists));
      addTearDown(bloc.close);
      final failed = bloc.stream.firstWhere((state) => state.syncStage == 'failed');
      bloc.add(const PlaylistsStarted());
      await failed;
    }

    Future<void> remove(String id) async {
      bloc.add(PlaylistRemovedEvent(id));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    test('the last playlist leaves none active', () async {
      await start([first]);
      await remove('a');

      expect(bloc.state.playlists, isEmpty);
      expect(bloc.state.active, isNull);
      expect(bloc.state.error, isNull, reason: 'the error was about the removed playlist');
      expect(playlists.active, isNull);
    });

    test('the active playlist hands over to another, and refreshes it', () async {
      await start([first, second]);
      expect(bloc.state.active?.id, 'b');
      final refreshed = bloc.stream.firstWhere((s) => s.syncing && s.active?.id == 'a');
      await remove('b');

      expect(bloc.state.active?.id, 'a');
      await refreshed.timeout(const Duration(seconds: 2));
    });

    test('another playlist leaves the active one alone', () async {
      await start([first, second]);
      var syncs = 0;
      final sub = bloc.stream.listen((s) => syncs += s.syncing ? 1 : 0);
      addTearDown(sub.cancel);
      await remove('a');

      expect(bloc.state.active?.id, 'b');
      expect(syncs, 0);
    });
  });
}
