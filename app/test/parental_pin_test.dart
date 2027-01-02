import 'dart:convert';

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
import 'package:re_iptv/core/utils/formatters.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/repositories/content_repository.dart';
import 'package:re_iptv/data/repositories/playlist_repository.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/app_storage.dart';
import 'package:re_iptv/features/content/content_browser.dart';
import 'package:re_iptv/features/movies/movie_detail_screen.dart';
import 'package:re_iptv/features/player/player_screen.dart';
import 'package:re_iptv/features/replay/replay_screen.dart';
import 'package:re_iptv/features/search/search_screen.dart';
import 'package:re_iptv/features/series/series_detail_screen.dart';
import 'package:re_iptv/features/settings/settings_screen.dart';
import 'package:re_iptv/widgets/pill_button.dart';
import 'package:re_iptv/features/splash/splash_screen.dart';
import 'package:re_iptv/widgets/refresh_failure_notice.dart';

/// A hidden category asks for the PIN wherever something in it can be played, and
/// the settings that could lift the lock ask for it too. Each screen is driven for
/// real: one that forgets the PIN goes on to the player, and no prompt appears.
void main() {
  const playlist = Playlist(
    id: 'p1',
    name: 'One',
    url: 'http://127.0.0.1:1',
    username: 'user',
    password: 'pass',
  );
  const movie = Movie(streamId: 7, name: 'Locked film', categoryId: 'locked');
  const series = Series(seriesId: 3, name: 'Locked series', categoryId: 'locked');
  const channel = Channel(
    streamId: 1,
    name: 'Locked channel',
    categoryId: 'locked',
    hasArchive: true,
    archiveDuration: 2,
  );
  final prompt = find.text('Unlock');

  late AppStorage storage;
  late SettingsBloc settings;
  late PlaylistBloc playlistBloc;

  setUp(() async {
    // The title bar asks the desktop window about itself, and there is none here.
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async => call.method.startsWith('is') ? false : null,
    );
    // Kept in memory: a write to a real file begun inside a widget test's fake
    // clock never finishes, and closing the box waits for it.
    await Hive.openBox<dynamic>(HiveBoxes.content(playlist.id), bytes: Uint8List(0));
    storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings, bytes: Uint8List(0));
    final config = AppConfig.fromJson(const {});
    final playlists = PlaylistRepository(storage, config);
    final content = ContentRepository(storage, playlists);
    await playlists.add(playlist);

    final box = await storage.openContentBox(playlist.id);
    await storage.saveChannels(box, const [channel]);
    await storage.saveMovies(box, const [movie]);
    await storage.saveSeries(box, const [series]);
    await box.put(
      'series-info-3',
      json.encode({
        'series': series.toJson(),
        'seasons': [1],
        'episodes': {
          '1': [const Episode(id: '9', episodeNum: 1, season: 1, title: 'Pilot').toJson()],
        },
      }),
    );
    // Read once here: decoding happens in an isolate, which a widget test's fake
    // clock never lets finish.
    await content.channels(playlist);
    await content.movies(playlist);
    await content.series(playlist);
    for (final kind in ContentKind.values) {
      await content.categories(playlist, kind);
    }

    getIt
      ..registerSingleton<AppConfig>(config)
      ..registerSingleton<AppStorage>(storage)
      ..registerSingleton<PlaylistRepository>(playlists)
      ..registerSingleton<ContentRepository>(content);

    settings = SettingsBloc(storage, config)
      ..add(const PinChanged('1234'))
      ..add(const CategoryVisibilityToggled(ContentKind.movie, 'locked'));
    playlistBloc = PlaylistBloc(playlists, content);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  tearDown(() async {
    await settings.close();
    await playlistBloc.close();
    await getIt.reset();
    await Hive.close();
  });

  /// Lets the real file and network work behind a screen finish, then draws it.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1400, 1000);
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
          builder: (_, child) => RefreshFailureNotice(child: child!),
          home: screen,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder.first);
    await settle(tester);
  }

  Future<void> enterPin(WidgetTester tester, String pin) async {
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      pin,
    );
    await tap(tester, prompt);
  }

  testWidgets('a film in a hidden category asks for the PIN', (tester) async {
    await open(tester, const MovieDetailScreen(movie: movie));
    await tap(tester, find.textContaining('Play'));

    expect(prompt, findsOneWidget);
  });

  testWidgets('an episode in a hidden category asks for the PIN', (tester) async {
    await open(tester, const SeriesDetailScreen(series: series));
    await tap(tester, find.textContaining('Pilot'));

    expect(prompt, findsOneWidget);
  });

  testWidgets('a hidden channel found by search asks for the PIN', (tester) async {
    await open(tester, const SearchScreen());
    await tester.enterText(find.byType(TextField).first, 'locked');
    await settle(tester);
    await tap(tester, find.text('Locked channel'));

    expect(prompt, findsOneWidget);
  });

  testWidgets('catch-up on a hidden channel asks for the PIN', (tester) async {
    await open(tester, const ReplayScreen());
    await tap(tester, find.text('Locked channel'));
    await tap(tester, find.widgetWithText(PillButton, 'Play'));

    expect(prompt, findsOneWidget);
  });

  testWidgets('the PIN cannot be changed or turned off without it', (tester) async {
    await open(tester, const SettingsScreen());
    await tap(tester, find.text('parental_control'));

    expect(prompt, findsOneWidget);
    expect(find.text('Disable'), findsNothing);

    await enterPin(tester, '9999');
    expect(find.text('Disable'), findsNothing);
    expect(settings.state.pin, '1234');

    await tap(tester, find.text('parental_control'));
    await enterPin(tester, '1234');
    expect(find.text('Disable'), findsOneWidget);
  });

  testWidgets('a category cannot be unhidden without the PIN', (tester) async {
    await open(tester, const SettingsScreen());
    await tap(tester, find.text('hide_movie_categories'));

    expect(prompt, findsOneWidget);
    expect(find.text('Hide movie categories'), findsNothing);
  });

  testWidgets('setting a first PIN does not ask for one', (tester) async {
    settings.add(const PinChanged(''));
    await open(tester, const SettingsScreen());
    await tap(tester, find.text('parental_control'));

    expect(prompt, findsNothing);
    expect(find.text('Disable'), findsOneWidget);
  });

  testWidgets('a new PIN is four to six digits', (tester) async {
    settings.add(const PinChanged(''));
    await open(tester, const SettingsScreen());
    await tap(tester, find.text('parental_control'));
    final field = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

    await tester.enterText(field, '12');
    await tap(tester, find.text('Save'));
    expect(settings.state.pin, '');
    expect(find.text('Disable'), findsOneWidget, reason: 'the dialog stays open');

    // The prompt only accepts digits, so anything else would lock its owner out.
    await tester.enterText(field, '12ab56');
    await tap(tester, find.text('Save'));
    expect(settings.state.pin, '1256');
  });

  group('a forgotten PIN', () {
    final fields =
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

    Future<void> forget(WidgetTester tester) async {
      await open(tester, const SettingsScreen());
      await tap(tester, find.text('parental_control'));
      await tap(tester, find.text('Forgot PIN?'));
    }

    Future<void> save(WidgetTester tester, List<Playlist> playlists) =>
        tester.runAsync(() => storage.savePlaylists(playlists));

    testWidgets('is replaced with the login, and the playlists stay', (tester) async {
      await forget(tester);
      await tester.enterText(fields, 'pass');
      await tap(tester, find.text('Continue'));
      expect(settings.state.pin, '1234', reason: 'kept until a new one is saved');

      await tester.enterText(fields, '5678');
      await tap(tester, find.text('Save'));

      expect(settings.state.pin, '5678');
      expect(storage.pin, '5678');
      expect(storage.loadPlaylists(), [playlist]);
      expect(settings.state.isHidden('locked'), isTrue);
    });

    testWidgets('is kept when the password is wrong or missing', (tester) async {
      await forget(tester);
      for (final guess in ['', 'user', 'PASS']) {
        await tester.enterText(fields, guess);
        await tap(tester, find.text('Continue'));
        expect(find.textContaining('does not match'), findsOneWidget, reason: guess);
        expect(find.text('Save'), findsNothing);
      }
      expect(settings.state.pin, '1234');
    });

    testWidgets('cannot be reset with a playlist added for the purpose', (tester) async {
      await save(tester, const [
        playlist,
        Playlist(
          id: 'p2',
          name: 'Made up',
          url: 'http://x',
          username: 'a',
          password: 'known',
        ),
      ]);
      await forget(tester);
      expect(fields, findsNWidgets(2));

      await tester.enterText(fields.at(0), 'guess');
      await tester.enterText(fields.at(1), 'known');
      await tap(tester, find.text('Continue'));

      expect(find.textContaining('does not match'), findsOneWidget);
    });

    testWidgets('takes the full address of an M3U playlist', (tester) async {
      await save(tester, const [
        playlist,
        Playlist(
          id: 'p2',
          name: 'List',
          url: 'http://tv.example/get.php?password=abc',
          type: PlaylistType.m3u,
        ),
      ]);
      await forget(tester);

      await tester.enterText(fields.at(0), 'pass');
      await tester.enterText(fields.at(1), 'http://tv.example');
      await tap(tester, find.text('Continue'));
      expect(find.textContaining('does not match'), findsOneWidget);

      await tester.enterText(fields.at(1), ' tv.example/get.php?password=abc ');
      await tap(tester, find.text('Continue'));
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('is not reset with an address the app shows', (tester) async {
      await save(tester, const [
        playlist,
        Playlist(
          id: 'p2',
          name: 'Open list',
          url: 'http://tv.example',
          type: PlaylistType.m3u,
        ),
      ]);
      await forget(tester);

      expect(find.textContaining('"Open list" has no login'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
    });

    testWidgets('is not reset when there is no playlist to check', (tester) async {
      await save(tester, const []);
      await forget(tester);

      expect(find.textContaining('Add your playlist first'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
    });

    test('is not given away by an error that quotes the address', () {
      const error = 'HttpException: Connection closed, '
          'uri = http://tv.example/player_api.php?username=user&password=pass';

      expect(withoutAddresses(error), 'HttpException: Connection closed, uri = the server');
    });
  });

  group('a refresh that fails', () {
    testWidgets('says so on the screen that asked for it', (tester) async {
      await open(
        tester,
        const ContentBrowserScreen(kind: ContentKind.movie, heading: 'Movies'),
      );
      await tap(tester, find.byTooltip('Reload from server'));

      expect(find.textContaining('could not be refreshed'), findsOneWidget);
    });

    testWidgets('says so when the app opens on saved content', (tester) async {
      await open(tester, const SplashScreen());

      expect(find.textContaining('could not be refreshed'), findsOneWidget);
    });
  });

  group('leaving the player', () {
    /// Plays what [play] points at, stores a position the way the player does, and
    /// comes back. libmpv is not there in a test, so the player itself only shows
    /// an error; what is under test is the page waiting underneath it.
    Future<void> playAndReturn(WidgetTester tester, Finder play, WatchProgress progress) async {
      settings.add(const PinChanged(''));
      await settle(tester);
      await tester.tap(play.first);
      await settle(tester);
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect('${tester.takeException()}', contains('MediaKit'));

      await getIt<ContentRepository>().saveProgress(playlist, progress);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle(tester);
      expect(find.byType(PlayerScreen), findsNothing);
    }

    WatchProgress half(String id, String kind) => WatchProgress(
          id: id,
          kind: kind,
          title: id,
          position: const Duration(minutes: 30),
          duration: const Duration(minutes: 60),
          updatedAt: DateTime(2026),
          parentId: 3,
        );

    testWidgets('shows where the film was left', (tester) async {
      await open(tester, const MovieDetailScreen(movie: movie));
      expect(find.text('Resume'), findsNothing);

      await playAndReturn(tester, find.textContaining('Play'), half('7', 'movie'));

      expect(tester.takeException(), isNull);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('shows where the episode was left', (tester) async {
      await open(tester, const SeriesDetailScreen(series: series));
      expect(find.byType(LinearProgressIndicator), findsNothing);

      await playAndReturn(tester, find.textContaining('Pilot'), half('3:9', 'episode'));

      expect(tester.takeException(), isNull);
      // At the top of the page, and on the episode itself.
      expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
      expect(find.textContaining('Resume'), findsOneWidget);
    });
  });

  testWidgets('a series whose details cannot be fetched does not load for ever', (tester) async {
    await open(
      tester,
      const SeriesDetailScreen(series: Series(seriesId: 4, name: 'Unreachable')),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Unreachable'), findsOneWidget);
    expect(find.textContaining('No episodes found'), findsOneWidget);
  });
}
