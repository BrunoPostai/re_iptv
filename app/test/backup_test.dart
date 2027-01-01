import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:re_iptv/blocs/playlist_bloc.dart';
import 'package:re_iptv/blocs/settings_bloc.dart';
import 'package:re_iptv/core/config/app_config.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/core/di/injector.dart';
import 'package:re_iptv/core/theme/app_theme.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/backup_repository.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';
import 'package:re_iptv/data/storage/backup_codec.dart';
import 'package:re_iptv/data/storage/secret_protector.dart';
import 'package:re_iptv/features/playlist/playlist_screen.dart';
import 'package:re_iptv/features/settings/backup_dialog.dart';

/// A key that belongs to one device.
class _DeviceKey implements SecretProtector {
  const _DeviceKey(this.key);
  final int key;

  @override
  Future<Uint8List> protect(Uint8List plain) async => Uint8List.fromList([key, ...plain]);

  @override
  Future<Uint8List> unprotect(Uint8List sealed) async =>
      sealed.first == key ? sealed.sublist(1) : throw const OSError('wrong key');
}

/// Skips the encryption: its slowness needs an isolate, which a widget test's fake
/// clock never lets finish.
class _PlainCodec implements BackupCodec {
  const _PlainCodec();

  @override
  Future<Uint8List> encode(Map<String, dynamic> content, String password) async =>
      utf8.encode(json.encode([password, content]));

  @override
  Future<Map<String, dynamic>> decode(Uint8List file, String password) async {
    final [made, content] = json.decode(utf8.decode(file)) as List;
    if (made != password) throw const WrongBackupPassword();
    return content as Map<String, dynamic>;
  }
}

class _FakeFiles implements BackupFiles {
  Uint8List? file;
  bool opened = false;

  @override
  Future<bool> save(Uint8List bytes) async {
    file = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async {
    opened = true;
    return file;
  }
}

void main() {
  const password = 'correct horse';
  const xtream = Playlist(
    id: 'pc-1',
    name: 'Living room',
    url: 'http://panel.example:8080',
    username: 'some-user',
    password: 'hunter2-secret',
  );
  const m3u = Playlist(
    id: 'pc-2',
    name: 'Bedroom',
    url: 'http://m3u.example/get.php?username=u&password=m3u-secret',
    type: PlaylistType.m3u,
    epgUrl: 'http://m3u.example/epg',
  );

  WatchProgress progress(String id, int minutes, int day) => WatchProgress(
        id: id,
        kind: 'movie',
        title: 'Film $id',
        position: Duration(minutes: minutes),
        duration: const Duration(minutes: 90),
        updatedAt: DateTime(2026, 12, day),
      );

  group('between two devices', () {
    late Directory root;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      root = await Directory.systemTemp.createTemp('re_iptv_backup');
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    /// Starts the app on the device called [name].
    Future<({PlaylistRepository playlists, ContentRepository content, BackupRepository backup})>
        device(String name, {int key = 1}) async {
      await Hive.close();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => '${root.path}/$name',
      );
      final storage = AppStorage(protector: _DeviceKey(key));
      await storage.init();
      final playlists = PlaylistRepository(storage, AppConfig.fromJson(const {}));
      final content = ContentRepository(storage, playlists);
      return (playlists: playlists, content: content, backup: BackupRepository(playlists, content));
    }

    Future<Uint8List> backupOfThePc() async {
      final pc = await device('pc');
      await pc.playlists.add(m3u);
      await pc.playlists.add(xtream);
      await pc.content.toggleFavorite(xtream, ContentKind.live, 5);
      await pc.content.toggleFavorite(xtream, ContentKind.movie, 6);
      await pc.content.toggleFavorite(m3u, ContentKind.series, 7);
      await pc.content.markWatched(xtream, ContentKind.live, 8);
      await pc.content.markWatched(xtream, ContentKind.live, 9);
      await pc.content.saveProgress(xtream, progress('20', 30, 10));
      return pc.backup.create(password);
    }

    test('a new one gets the playlists with their logins, favourites and history', () async {
      final file = await backupOfThePc();
      final phone = await device('phone', key: 2);

      expect(await phone.backup.restore(file, password), (added: 2, merged: 0));

      // Started again, so that this is what was stored.
      final again = await device('phone', key: 2);
      expect(again.playlists.playlists, [m3u, xtream]);
      expect(again.playlists.active, xtream);
      expect(await again.content.favorites(xtream, ContentKind.live), ['5']);
      expect(await again.content.favorites(xtream, ContentKind.movie), ['6']);
      expect(await again.content.favorites(m3u, ContentKind.series), ['7']);
      expect(await again.content.watched(xtream, ContentKind.live), ['9', '8']);
      final resume = await again.content.continueWatching(xtream, ContentKind.movie);
      expect(resume.single.toJson(), progress('20', 30, 10).toJson());
    });

    test('the same account under another id is merged, and nothing is lost', () async {
      final file = await backupOfThePc();
      final phone = await device('phone');
      const own = Playlist(
        id: 'phone-1',
        name: 'My name for it',
        url: 'http://Panel.example:8080/',
        username: 'some-user',
        password: 'newer-password',
      );
      await phone.playlists.add(own);
      await phone.content.toggleFavorite(own, ContentKind.live, 1);
      await phone.content.saveProgress(own, progress('20', 50, 12));
      await phone.content.saveProgress(own, progress('21', 5, 1));

      for (var i = 0; i < 2; i++) {
        final result = await phone.backup.restore(file, password);
        expect(result, i == 0 ? (added: 1, merged: 1) : (added: 0, merged: 2));
        expect(phone.playlists.playlists, [own, m3u]);
        expect(phone.playlists.active, own);
        expect(await phone.content.favorites(own, ContentKind.live), ['1', '5']);
        final resume = await phone.content.continueWatching(own, ContentKind.movie);
        expect([for (final e in resume) (e.id, e.position.inMinutes)], [('20', 50), ('21', 5)]);
      }
    });

    test('a later resume position in the backup wins', () async {
      final file = await backupOfThePc();
      final phone = await device('phone');
      await phone.playlists.add(xtream);
      await phone.content.saveProgress(xtream, progress('20', 2, 1));

      await phone.backup.restore(file, password);

      final resume = await phone.content.continueWatching(xtream, ContentKind.movie);
      expect(resume.single.position, const Duration(minutes: 30));
    });

    test('a login that cannot be read here is left out, and is brought back', () async {
      final file = await backupOfThePc();
      final locked = await device('pc', key: 9);
      expect(locked.playlists.hasLogin(xtream), isFalse);
      expect(locked.backup.included, isEmpty);

      await locked.backup.restore(file, password);

      expect(locked.playlists.playlists, [m3u, xtream]);
      expect(locked.playlists.hasLogin(xtream), isTrue);
    });

    test('an id that is not a plain name is replaced', () async {
      final pc = await device('pc');
      final file = await const BackupCodec().encode({
        'playlists': [
          {
            'playlist': {...xtream.toJson(), 'id': '../../elsewhere'},
            'state': <String, dynamic>{},
          },
        ],
      }, password);
      await pc.backup.restore(file, password);
      expect(pc.playlists.playlists.single.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(pc.playlists.active?.username, 'some-user');
    });

    test('the file gives nothing away, and a file that cannot be read changes nothing', () async {
      final file = await backupOfThePc();
      final text = utf8.decode(file);
      for (final secret in ['hunter2', 'some-user', 'panel.example', 'm3u', 'Living', 'Film']) {
        expect(text, isNot(contains(secret)));
      }

      final phone = await device('phone');
      final changed = json.decode(text) as Map<String, dynamic>;
      final data = base64.decode(changed['data'] as String);
      data[20] ^= 1;
      Uint8List withHeader(Map<String, dynamic> fields) =>
          utf8.encode(json.encode({...changed, ...fields}));

      await expectLater(
        phone.backup.restore(file, 'wrong password'),
        throwsA(isA<WrongBackupPassword>()),
      );
      await expectLater(
        phone.backup.restore(withHeader({'data': base64.encode(data)}), password),
        throwsA(isA<WrongBackupPassword>()),
      );
      await expectLater(
        phone.backup.restore(withHeader({'version': 2}), password),
        throwsA(isA<BackupException>()
            .having((e) => e.message, 'message', contains('newer version'))),
      );
      for (final other in [<int>[], utf8.encode('{}'), utf8.encode('#EXTM3U'), [0xff, 0xfe]]) {
        await expectLater(
          phone.backup.restore(Uint8List.fromList(other), password),
          throwsA(isA<BackupException>()
              .having((e) => e.message, 'message', contains('not a backup'))),
        );
      }
      expect(phone.playlists.playlists, isEmpty);
    });
  });

  group('the dialogs', () {
    late _FakeFiles files;
    late SettingsBloc settings;
    late PlaylistBloc bloc;
    late PlaylistRepository playlists;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized()
          .defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('window_manager'),
            (call) async => call.method.startsWith('is') ? false : null,
          );
      // In memory: a write to a real file never finishes under the fake clock.
      await Hive.openBox<dynamic>(HiveBoxes.content(xtream.id), bytes: Uint8List(0));
      final config = AppConfig.fromJson(const {});
      final storage = AppStorage()
        ..settings = await Hive.openBox<dynamic>(HiveBoxes.settings, bytes: Uint8List(0));
      playlists = PlaylistRepository(storage, config);
      final content = _NoDownloads(storage, playlists);
      files = _FakeFiles();
      settings = SettingsBloc(storage, config);
      bloc = PlaylistBloc(playlists, content);
      getIt
        ..registerSingleton<AppConfig>(config)
        ..registerSingleton<AppStorage>(storage)
        ..registerSingleton<PlaylistRepository>(playlists)
        ..registerSingleton<ContentRepository>(content)
        ..registerSingleton(BackupRepository(playlists, content, const _PlainCodec()));
    });

    tearDown(() async {
      await settings.close();
      await bloc.close();
      await getIt.reset();
      await Hive.close();
    });

    Future<void> show(WidgetTester tester, Widget home) => tester.pumpWidget(
          MultiBlocProvider(
            providers: [
              BlocProvider.value(value: settings),
              BlocProvider.value(value: bloc),
            ],
            child: MaterialApp(
              theme: AppTheme.build(getIt<AppConfig>().defaultTheme),
              home: home,
            ),
          ),
        );

    /// Runs what stores something outside the fake clock, which would never let the
    /// write finish.
    Future<void> real(WidgetTester tester, Future<void> Function() action) async {
      await tester.runAsync(() async {
        await action();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    }

    Future<void> withPin(WidgetTester tester) => real(tester, () async {
          await playlists.add(xtream);
          settings.add(const PinChanged('1234'));
        });

    Future<void> openDialog(WidgetTester tester, String choice) async {
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showBackupDialog(context, files: files),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }

    testWidgets('a backup asks for the PIN, then for a password typed twice', (tester) async {
      await withPin(tester);
      await openDialog(tester, 'Create a backup');

      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();

      Future<void> submit(String first, String second) async {
        await tester.enterText(find.byType(TextField).first, first);
        await tester.enterText(find.byType(TextField).last, second);
        await real(tester, () => tester.tap(find.text('Continue')));
      }

      await submit('short', 'short');
      expect(find.text('Use at least 8 characters.'), findsOneWidget);
      await submit(password, 'something else');
      expect(find.text('The two passwords are not the same.'), findsOneWidget);
      expect(files.file, isNull);
      await submit(password, password);
      expect(files.file, isNotNull);
      expect(find.text('Backup saved.'), findsOneWidget);
    });

    for (final choice in ['Create a backup', 'Restore a backup']) {
      testWidgets('a wrong PIN stops at: $choice', (tester) async {
        await withPin(tester);
        await openDialog(tester, choice);
        await tester.enterText(find.byType(TextField), '9999');
        await tester.tap(find.text('Unlock'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(files.file, isNull);
        expect(files.opened, isFalse);
      });
    }

    testWidgets('a mistyped password can be corrected, and the playlist appears', (tester) async {
      files.file = await const _PlainCodec().encode({
        'playlists': [
          {'playlist': xtream.toJson(), 'state': <String, dynamic>{}},
        ],
      }, password);
      await openDialog(tester, 'Restore a backup');

      await tester.enterText(find.byType(TextField), 'wrong');
      await real(tester, () => tester.tap(find.text('Restore')));
      expect(find.text('That password does not open this backup.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), password);
      await real(tester, () => tester.tap(find.text('Restore')));
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Playlists added: 1'), findsOneWidget);
      expect(bloc.state.playlists, [xtream]);
      expect(bloc.state.active, xtream);
    });

    for (final size in const [Size(390, 800), Size(1200, 800)]) {
      testWidgets('a new installation offers to restore at ${size.width}', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await show(tester, const PlaylistScreen());
        await tester.pump();
        expect(find.byIcon(Icons.settings_backup_restore), findsOneWidget);
      });
    }
  });
}

/// The provider is not part of this.
class _NoDownloads extends ContentRepository {
  _NoDownloads(super.storage, super.playlists);

  @override
  Future<bool> needsSync(Playlist playlist) async => false;
}
