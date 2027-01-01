import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/playlist_bloc.dart';
import 'package:re_iptv/blocs/settings_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';
import 'package:re_iptv/data/storage/secret_protector.dart';

/// Stands in for the operating system's key. Sealed bytes carry the key they were
/// made with, so another key is refused the way a real one refuses.
class _FakeProtector implements SecretProtector {
  _FakeProtector({this.key = 7});

  final int key;
  bool refuses = false;
  bool garbles = false;

  @override
  Future<Uint8List> protect(Uint8List plain) async {
    if (refuses) throw const OSError('no key today');
    return Uint8List.fromList([key, for (final b in plain) b ^ 0x5a]);
  }

  @override
  Future<Uint8List> unprotect(Uint8List sealed) async {
    if (refuses || sealed.first != key) throw const OSError('wrong key');
    final plain = [for (final b in sealed.skip(1)) b ^ 0x5a];
    return Uint8List.fromList(garbles ? plain.reversed.toList() : plain);
  }
}

/// Passwords and the PIN are kept sealed by the operating system, and an update
/// must carry over what an older version stored in plain text. Every test goes
/// through a real box file, because what is left in the file is the point.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const xtream = Playlist(
    id: 'p1',
    name: 'Living room',
    url: 'http://panel.example:8080',
    username: 'bruno-user',
    password: 'hunter2-secret',
    isProtected: true,
  );
  const m3u = Playlist(
    id: 'p2',
    name: 'Bedroom',
    url: 'http://m3u.example/get.php?username=m3u-user&password=m3u-secret',
    type: PlaylistType.m3u,
    epgUrl: 'http://m3u.example/xmltv.php?password=epg-secret',
  );
  const pin = '730462';
  const secrets = [
    'hunter2-secret', 'bruno-user', 'm3u-secret', 'm3u-user', 'epg-secret', pin, //
  ];

  late Directory support;
  late _FakeProtector protector;

  String boxDir() => '${support.path}${Platform.pathSeparator}localData';

  setUp(() async {
    support = await Directory.systemTemp.createTemp('re_iptv_secrets');
    protector = _FakeProtector();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => support.path,
    );
  });

  tearDown(() async {
    await Hive.close();
    if (support.existsSync()) await support.delete(recursive: true);
  });

  /// Starts the app's storage afresh, the way a launch does.
  Future<AppStorage> launch([SecretProtector? using]) async {
    await Hive.close();
    final storage = AppStorage(protector: using ?? protector);
    await storage.init();
    return storage;
  }

  /// Leaves behind exactly what version 1.0.4 did.
  Future<void> installedBefore() async {
    Hive.init(boxDir());
    await Directory(boxDir()).create(recursive: true);
    final box = await Hive.openBox<dynamic>(HiveBoxes.settings);
    await box.put(StoreKeys.playlists, json.encode([xtream.toJson(), m3u.toJson()]));
    await box.put(StoreKeys.recentPlaylistId, 'p2');
    await box.put(StoreKeys.lockCode, pin);
    await box.put(StoreKeys.theme, 'some-theme');
    await box.close();
  }

  Future<String> fileText() async {
    await Hive.close();
    final file = File('${boxDir()}${Platform.pathSeparator}${HiveBoxes.settings}.hive');
    return latin1.decode(await file.readAsBytes());
  }

  Future<List<String>> secretsOnDisk() async {
    final text = await fileText();
    return secrets.where(text.contains).toList();
  }

  group('updating from a version that stored plain text', () {
    test('keeps every playlist, the PIN and the other settings', () async {
      await installedBefore();

      for (var start = 1; start <= 3; start++) {
        final storage = await launch();
        expect(storage.loadPlaylists(), [xtream, m3u], reason: 'launch $start');
        expect(storage.pin, pin, reason: 'launch $start');
        expect(storage.recentPlaylistId, 'p2');
        expect(storage.readSetting(StoreKeys.theme, ''), 'some-theme');
      }
    });

    test('leaves no password or PIN in the file', () async {
      await installedBefore();
      expect(await secretsOnDisk(), secrets, reason: 'the old version did');

      await launch();

      expect(await secretsOnDisk(), isEmpty);
    });

    test('clears the old text when the first try was cut short', () async {
      await installedBefore();
      await launch();
      final sealed = Hive.box<dynamic>(HiveBoxes.settings).toMap();
      await Hive.close();
      // The sealed values made it to the file; the tidying after them did not.
      await File('${boxDir()}${Platform.pathSeparator}${HiveBoxes.settings}.hive').delete();
      await installedBefore();
      final box = await Hive.openBox<dynamic>(HiveBoxes.settings);
      await box.put(StoreKeys.playlists, sealed[StoreKeys.playlists]);
      await box.put(StoreKeys.lockCode, sealed[StoreKeys.lockCode]);
      expect(await secretsOnDisk(), secrets);

      final storage = await launch();

      expect(storage.loadPlaylists(), [xtream, m3u]);
      expect(await secretsOnDisk(), isEmpty);
    });

    test('changes nothing while the system refuses, and seals at a later start', () async {
      await installedBefore();
      protector.refuses = true;
      var storage = await launch();
      expect(storage.loadPlaylists(), [xtream, m3u]);
      expect(storage.pin, pin);

      protector.refuses = false;
      storage = await launch();
      expect(storage.loadPlaylists(), [xtream, m3u]);
      expect(storage.pin, pin);
      expect(await secretsOnDisk(), isEmpty);
    });

    test('does not trust a seal that does not open to the same thing', () async {
      await installedBefore();
      protector.garbles = true;
      await launch();

      protector.garbles = false;
      final storage = await launch();
      expect(storage.loadPlaylists(), [xtream, m3u]);
      expect(storage.pin, pin);
    });
  });

  test('a playlist list that cannot be understood is left alone', () async {
    await installedBefore();
    final odd = json.encode([xtream.toJson(), {...m3u.toJson(), 'playlist_type': 5}]);
    await (await Hive.openBox<dynamic>(HiveBoxes.settings)).put(StoreKeys.playlists, odd);

    final storage = await launch();

    expect(storage.loadPlaylists(), isEmpty);
    expect(storage.pin, pin);
    expect(storage.settings.get(StoreKeys.playlists), odd);
  });

  test('a new playlist and a new PIN are sealed from the start', () async {
    var storage = await launch();
    await storage.savePlaylists(const [xtream, m3u]);
    await storage.savePin(pin);
    expect(await secretsOnDisk(), isEmpty);

    storage = await launch();
    expect(storage.loadPlaylists(), [xtream, m3u]);
    expect(storage.pin, pin);
  });

  test('the PIN set in the settings is sealed and comes back', () async {
    final config = AppConfig.fromJson(const {});
    final settings = SettingsBloc(await launch(), config)..add(const PinChanged(pin));
    await settings.stream.firstWhere((s) => s.pin == pin);
    await settings.close();
    expect(await secretsOnDisk(), isEmpty);

    final reopened = SettingsBloc(await launch(), config)..add(const SettingsStarted());
    addTearDown(reopened.close);
    expect((await reopened.stream.firstWhere((s) => s.ready)).pin, pin);
  });

  test('turning the PIN off lasts', () async {
    var storage = await launch();
    await storage.savePin(pin);
    await storage.savePin('');
    storage = await launch();

    expect(storage.pin, '');
  });

  test('two saves at once end with the later one', () async {
    var storage = await launch();
    await Future.wait([
      storage.savePlaylists(const [xtream, m3u]),
      storage.savePlaylists(const [m3u]),
    ]);
    expect(storage.loadPlaylists(), [m3u]);

    storage = await launch();
    expect(storage.loadPlaylists(), [m3u]);
  });

  group('sealed by a key that is gone, as on a new phone', () {
    setUp(() async {
      await installedBefore();
      await launch();
    });

    test('the playlists are still listed, without their logins', () async {
      final storage = await launch(_FakeProtector(key: 8));

      expect(storage.loadPlaylists().map((p) => p.name), ['Living room', 'Bedroom']);
      expect(storage.loadPlaylists().map((p) => p.password), ['', '']);
      expect(storage.isUnreadable('p1'), isTrue);
      expect(storage.pin, '');
    });

    test('nothing sealed is overwritten, so the key coming back restores it', () async {
      const added = Playlist(id: 'p3', name: 'New', url: 'http://new.example', password: 'x');
      var storage = await launch(_FakeProtector(key: 8));
      await storage.savePlaylists([...storage.loadPlaylists(), added]);

      storage = await launch();
      expect(storage.loadPlaylists().take(2), [xtream, m3u]);
      expect(storage.isUnreadable('p1'), isFalse);
      expect(storage.pin, pin);
    });

    test('a login entered again replaces the one that could not be read', () async {
      final other = _FakeProtector(key: 8);
      var storage = await launch(other);
      await storage.savePlaylists(const [xtream, m3u]);
      expect(storage.isUnreadable('p1'), isFalse);

      storage = await launch(other);
      expect(storage.loadPlaylists(), [xtream, m3u]);
    });

    test('a refresh says what to do instead of blaming the provider', () async {
      final storage = await launch(_FakeProtector(key: 8));
      final playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
      final content = ContentRepository(storage, playlists);
      final bloc = PlaylistBloc(playlists, content);
      addTearDown(bloc.close);
      final failed = bloc.stream.firstWhere((state) => state.syncStage == 'failed');
      bloc.add(const PlaylistsStarted());

      expect((await failed).error, contains('add it again'));
      await expectLater(
        content.sync(playlists.playlists.first),
        throwsA(isA<SourceRejectedException>()),
      );
    });
  });

  test('Windows itself seals and opens', () async {
    final text = utf8.encode('señha-Ω-hunter2');
    final sealed = await const DpapiProtector().protect(text);

    expect(latin1.decode(sealed), isNot(contains('hunter2')));
    expect(await const DpapiProtector().unprotect(sealed), text);
    sealed[sealed.length - 1] ^= 1;
    await expectLater(const DpapiProtector().unprotect(sealed), throwsA(isA<OSError>()));
  }, skip: Platform.isWindows ? false : 'needs Windows');
}
