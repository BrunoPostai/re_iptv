import 'package:flutter/material.dart';

import '../../core/platform/platform_window.dart';
import '../../data/sources/playlist_source.dart';
import '../content/content_browser.dart';
import '../desktop_home_screen.dart';
import '../home_screen.dart';
import '../live/live_screen.dart';
import '../playlist/playlist_screen.dart';
import '../replay/replay_screen.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import 'app_shell.dart';
import 'more_menu.dart';

/// The app's root once the splash hands over: four tabs and the More menu.
class MainShell extends StatelessWidget {
  const MainShell({super.key});

  Future<void> _more(BuildContext context) async {
    final choice = await showMoreMenu(context);
    if (!context.mounted || choice == null) return;

    final Widget destination = switch (choice) {
      MoreDestination.replay => const ReplayScreen(),
      MoreDestination.search => const SearchScreen(),
      MoreDestination.playlists => const PlaylistScreen(),
      MoreDestination.settings => const SettingsScreen(),
      // The account panel lives on the playlist screen; opening it there keeps
      // the sign-in story in one place until a dedicated page exists.
      MoreDestination.account => const PlaylistScreen(),
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => destination),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The bottom-tab shell is a phone shape. The desktop keeps the tile home it
    // has always had, with its title bar and pushed screens.
    if (!PlatformWindow.isMobile) return const DesktopHomeScreen();

    return AppShell(
      builders: [
        (context) => HomeScreen(onMenu: () => _more(context)),
        (context) => LiveScreen(onMenu: () => _more(context)),
        (context) => ContentBrowserScreen(
          kind: ContentKind.movie,
          heading: 'Movies',
          onMenu: () => _more(context),
        ),
        (context) => ContentBrowserScreen(
          kind: ContentKind.series,
          heading: 'Series',
          onMenu: () => _more(context),
        ),
      ],
    );
  }
}
