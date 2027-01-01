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
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';
import 'package:re_iptv/features/content/content_browser.dart';
import 'package:re_iptv/features/live/live_screen.dart';
import 'package:re_iptv/features/shell/app_shell.dart';

/// The phone keeps every tab it has shown alive, so a tab opened before the
/// playlist changed has to follow the change rather than go on showing the old one.
void main() {
  // Nothing listens on this port. Both catalogues are recent, so none is asked for.
  const first = Playlist(id: 'a', name: 'A', url: 'http://127.0.0.1:1', username: 'u', password: 'p');
  const second = Playlist(id: 'b', name: 'B', url: 'http://127.0.0.1:1', username: 'u', password: 'p');

  late SettingsBloc settings;
  late PlaylistBloc playlistBloc;

  setUp(() async {
    // The title bar asks the desktop window about itself, and there is none here.
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async => call.method.startsWith('is') ? false : null,
    );
    final storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings, bytes: Uint8List(0));
    final config = AppConfig.fromJson(const {});
    final playlists = PlaylistRepository(storage, config);
    final content = ContentRepository(storage, playlists);

    for (final playlist in [second, first]) {
      // Kept in memory: a write to a real file begun inside a widget test's fake
      // clock never finishes.
      await Hive.openBox<dynamic>(HiveBoxes.content(playlist.id), bytes: Uint8List(0));
      await playlists.add(playlist);
      final box = await storage.openContentBox(playlist.id);
      final name = playlist.name;
      await storage.saveCatalogue(
        box,
        categories: {
          for (final kind in [ContentKindKey.live, ContentKindKey.movie, ContentKindKey.series])
            kind: [Category(id: '1', name: '$name category')],
        },
        channels: [Channel(streamId: 1, name: '$name channel', categoryId: '1')],
        movies: [Movie(streamId: 1, name: '$name film', categoryId: '1')],
        series: [Series(seriesId: 1, name: '$name series', categoryId: '1')],
        updatedAt: DateTime.now(),
      );
    }

    getIt
      ..registerSingleton<AppConfig>(config)
      ..registerSingleton<AppStorage>(storage)
      ..registerSingleton<PlaylistRepository>(playlists)
      ..registerSingleton<ContentRepository>(content);
    settings = SettingsBloc(storage, config);
    playlistBloc = PlaylistBloc(playlists, content);
    final ready = playlistBloc.stream.firstWhere((s) => s.ready);
    playlistBloc.add(const PlaylistsStarted());
    await ready;
  });

  tearDown(() async {
    await settings.close();
    await playlistBloc.close();
    await getIt.reset();
    await Hive.close();
  });

  /// Lets the decoding and network work behind a screen finish, then draws it.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> tab(WidgetTester tester, String name) async {
    await tester.tap(find.text(name).last);
    await settle(tester);
  }

  /// The phone's shell, with Live, Movies and Series each already visited.
  Future<void> openTabs(WidgetTester tester) async {
    // Still a phone to the layout, with room for the test font's wide letters.
    tester.view.physicalSize = const Size(590, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<SettingsBloc>.value(value: settings),
          BlocProvider<PlaylistBloc>.value(value: playlistBloc),
        ],
        child: MaterialApp(
          theme: AppTheme.build(settings.state.theme),
          home: AppShell(
            builders: [
              (_) => const SizedBox.shrink(),
              (_) => LiveScreen(onMenu: () {}),
              (_) => ContentBrowserScreen(kind: ContentKind.movie, heading: 'Movies', onMenu: () {}),
              (_) => ContentBrowserScreen(kind: ContentKind.series, heading: 'Series', onMenu: () {}),
            ],
          ),
        ),
      ),
    );
    for (final (name, item) in [('Live', 'channel'), ('Movies', 'film'), ('Series', 'series')]) {
      await tab(tester, name);
      expect(find.text('A $item'), findsWidgets);
    }
  }

  testWidgets('tabs already opened show the playlist switched to', (tester) async {
    await openTabs(tester);

    playlistBloc.add(const PlaylistSelected('b'));
    await settle(tester);

    for (final (name, item) in [('Live', 'channel'), ('Movies', 'film'), ('Series', 'series')]) {
      await tab(tester, name);
      expect(find.text('A $item'), findsNothing, reason: name);
      expect(find.text('B $item'), findsWidgets, reason: name);
    }
  });

  testWidgets('a search typed for the old playlist does not filter the new one', (tester) async {
    await openTabs(tester);
    await tab(tester, 'Live');
    await tester.enterText(find.byType(TextField), 'A chan');
    await settle(tester);

    playlistBloc.add(const PlaylistSelected('b'));
    await settle(tester);

    expect(find.text('A chan'), findsNothing);
    expect(find.text('B channel'), findsOneWidget);
  });

  testWidgets('removing every playlist empties the tabs', (tester) async {
    await openTabs(tester);

    playlistBloc
      ..add(const PlaylistRemovedEvent('b'))
      ..add(const PlaylistRemovedEvent('a'));
    await settle(tester);

    for (final (name, item) in [('Live', 'channel'), ('Movies', 'film'), ('Series', 'series')]) {
      await tab(tester, name);
      expect(find.text('A $item'), findsNothing, reason: name);
    }
  });
}
