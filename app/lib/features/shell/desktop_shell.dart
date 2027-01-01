import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/theme/app_theme.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/shell_scope.dart';
import '../content/content_browser.dart';
import '../home_screen.dart';
import '../live/live_screen.dart';
import '../playlist/playlist_screen.dart';
import '../replay/replay_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';

enum _Place { home, live, movies, series, replay, search }

/// The desktop's root: a side menu, and the chosen screen beside it.
///
/// A screen is built on its first visit and kept, so going back to it finds the
/// same category and scroll position. Live TV is the exception: it is taken down
/// on leaving, because its preview holds a stream open and many playlists only
/// allow one.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  _Place _place = _Place.home;
  final Set<_Place> _visited = {_Place.home};

  /// Counts visits to Home, which reads its lists again on each: what there is
  /// to continue usually changed on the screen just left.
  int _homeVisits = 0;

  void _go(_Place place) {
    if (place == _place) return;
    // Everything but Home and the settings reads a playlist; without one the
    // useful place to be is where one is added.
    if (place != _Place.home && context.read<PlaylistBloc>().state.active == null) {
      _open(const PlaylistScreen());
      return;
    }
    setState(() {
      if (_place == _Place.live) _visited.remove(_Place.live);
      if (place == _Place.home) _homeVisits++;
      _place = place;
      _visited.add(place);
    });
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) setState(() => _homeVisits++);
  }

  Widget _screen(_Place place, String Function(String) t) => switch (place) {
        _Place.home => HomeScreen(
            visit: _homeVisits,
            onPlaylists: () => _open(const PlaylistScreen()),
          ),
        _Place.live => const LiveScreen(),
        _Place.movies => ContentBrowserScreen(kind: ContentKind.movie, heading: t('movies')),
        _Place.series => ContentBrowserScreen(kind: ContentKind.series, heading: t('series')),
        _Place.replay => const ReplayScreen(),
        _Place.search => const SearchScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final config = getIt<AppConfig>();
    final features = config.features;
    final settings = context.watch<SettingsBloc>().state;
    final t = settings.l10n.t;

    Widget item(_Place place, IconData icon, String label) => _RailItem(
          icon: icon,
          label: label,
          selected: place == _place,
          onTap: () => _go(place),
        );

    return Scaffold(
      backgroundColor: palette.ground,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 88,
            child: Column(
              children: [
                const SizedBox(height: 14),
                SizedBox(
                  height: 42,
                  child: Image.asset(
                    settings.theme.logoSmallFor(config.branding),
                    semanticLabel: config.branding.appName,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.play_circle_outline, size: 38, color: palette.accent),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  // The shortest window the app allows holds every entry; a
                  // taller text size may not.
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        item(_Place.home, Icons.home_outlined, 'Home'),
                        if (features.live) item(_Place.live, Icons.live_tv, t('live_tv')),
                        if (features.movies)
                          item(_Place.movies, Icons.movie_outlined, t('movies')),
                        if (features.series)
                          item(_Place.series, Icons.video_library_outlined, t('series')),
                        if (features.replay) item(_Place.replay, Icons.history, t('replay')),
                        if (features.search) item(_Place.search, Icons.search, t('search')),
                      ],
                    ),
                  ),
                ),
                if (features.changePlaylist)
                  _RailItem(
                    icon: Icons.playlist_play,
                    label: 'Playlists',
                    onTap: () => _open(const PlaylistScreen()),
                  ),
                if (features.settings)
                  _RailItem(
                    icon: Icons.settings_outlined,
                    label: t('settings'),
                    onTap: () => _open(const SettingsScreen()),
                  ),
                const SizedBox(height: 10),
              ],
            ),
          ),
          Expanded(
            child: ShellScope(
              child: Stack(
                children: [
                  IndexedStack(
                    index: _place.index,
                    sizing: StackFit.expand,
                    children: [
                      for (final place in _Place.values)
                        _visited.contains(place)
                            ? _screen(place, t)
                            : const SizedBox.shrink(),
                    ],
                  ),
                  const Positioned(left: 0, right: 0, bottom: 0, child: _SyncLine()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A playlist being downloaded, as a thin line along the bottom.
class _SyncLine extends StatelessWidget {
  const _SyncLine();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlaylistBloc>().state;
    if (!state.syncing) return const SizedBox.shrink();
    return LinearProgressIndicator(
      value: state.syncProgress == 0 ? null : state.syncProgress,
      minHeight: 3,
      backgroundColor: Colors.white10,
      valueColor: AlwaysStoppedAnimation(context.palette.accent),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = selected ? Colors.white : palette.muted;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 88,
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 52,
                  height: 30,
                  decoration: BoxDecoration(
                    color: selected ? palette.surfaceRaised : null,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(icon, size: 21, color: color),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
