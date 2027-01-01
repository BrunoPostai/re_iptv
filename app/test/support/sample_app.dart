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

/// The app's data layer over a made-up playlist, held in memory.
///
/// It is an M3U playlist with no stream addresses, so nothing in it can be
/// played and choosing a channel never reaches for the native player.
class SampleApp {
  SampleApp._(this.settings, this.playlists, this.content, this.playlist);

  final SettingsBloc settings;
  final PlaylistBloc playlists;
  final ContentRepository content;
  final Playlist playlist;

  static Future<SampleApp> start({
    List<Category> categories = const [Category(id: '1', name: 'General')],
    List<Channel> channels = const [],
    List<Movie> movies = const [],
    List<Series> series = const [],
    Map<int, List<EpgProgram>> guides = const {},
    List<String> favorites = const [],
    List<WatchProgress> progress = const [],
    AppConfig? config,
  }) async {
    // The title bar asks the desktop window about itself, and there is none here.
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => call.method.startsWith('is') ? false : null,
        );
    const playlist =
        Playlist(id: 'a', name: 'Living room', url: 'http://127.0.0.1:1', type: PlaylistType.m3u);
    final storage = AppStorage();
    storage.settings = await Hive.openBox<dynamic>(HiveBoxes.settings, bytes: Uint8List(0));
    final appConfig = config ?? AppConfig.fromJson(const {});
    final repository = PlaylistRepository(storage, appConfig);
    final content = ContentRepository(storage, repository);
    // Kept in memory: a write to a real file begun inside a widget test's fake
    // clock never finishes.
    await Hive.openBox<dynamic>(HiveBoxes.content(playlist.id), bytes: Uint8List(0));
    await repository.add(playlist);
    final box = await storage.openContentBox(playlist.id);
    await storage.saveCatalogue(
      box,
      categories: {
        for (final kind in [ContentKindKey.live, ContentKindKey.movie, ContentKindKey.series])
          kind: categories,
      },
      channels: channels,
      movies: movies,
      series: series,
      updatedAt: DateTime.now(),
    );
    final now = DateTime.now();
    final day = '${now.year}-${twoDigits(now.month)}-${twoDigits(now.day)}';
    for (final MapEntry(key: id, value: programs) in guides.entries) {
      await storage.saveEpgPrograms(box, '${ContentKeys.epg}-$day-$id', programs);
    }
    await storage.saveIdList(box, ContentRepository.favoriteKey(ContentKind.live), favorites);
    for (final item in progress.reversed) {
      await content.saveProgress(playlist, item);
    }

    getIt
      ..registerSingleton<AppConfig>(appConfig)
      ..registerSingleton<AppStorage>(storage)
      ..registerSingleton<PlaylistRepository>(repository)
      ..registerSingleton<ContentRepository>(content);
    final settings = SettingsBloc(storage, appConfig);
    final loaded = settings.stream.firstWhere((state) => state.ready);
    settings.add(const SettingsStarted());
    await loaded;
    final bloc = PlaylistBloc(repository, content);
    final ready = bloc.stream.firstWhere((state) => state.ready);
    bloc.add(const PlaylistsStarted());
    await ready;
    return SampleApp._(settings, bloc, content, playlist);
  }

  Future<void> stop() async {
    await settings.close();
    await playlists.close();
    await getIt.reset();
    await Hive.close();
  }

  Future<void> show(WidgetTester tester, Widget home, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<SettingsBloc>.value(value: settings),
          BlocProvider<PlaylistBloc>.value(value: playlists),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(settings.state.theme),
          home: home,
        ),
      ),
    );
    await settle(tester);
  }

  /// Lets the decoding behind a screen finish, then draws it.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }
}
