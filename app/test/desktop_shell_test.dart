import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/live/live_screen.dart';
import 'package:re_iptv/features/settings/settings_screen.dart';
import 'package:re_iptv/features/shell/desktop_shell.dart';
import 'package:re_iptv/widgets/channel_card.dart';

import 'support/sample_app.dart';

/// The window's side menu and the screens it leads to, over a real data layer.
void main() {
  const window = Size(1280, 760);

  Future<void> withApp(
    WidgetTester tester,
    Future<void> Function(SampleApp app) body, {
    int categories = 3,
  }) async {
    final now = DateTime.now();
    late SampleApp app;
    await tester.runAsync(() async {
      app = await SampleApp.start(
        categories: [
          for (var i = 0; i < categories; i++) Category(id: '$i', name: 'Category $i'),
        ],
        channels: [
          for (var i = 1; i <= 4; i++)
            Channel(streamId: i, num: i, name: 'Channel $i', categoryId: '${i % categories}'),
        ],
        movies: const [Movie(streamId: 1, name: 'A film', categoryId: '0')],
        guides: {
          1: [
            EpgProgram(
              title: 'The match',
              start: now.subtract(const Duration(minutes: 30)),
              end: now.add(const Duration(minutes: 30)),
            ),
          ],
        },
        favorites: ['1'],
      );
    });
    await app.show(tester, const DesktopShell(), size: window);
    await body(app);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(app.stop);
  }

  testWidgets('home shows the favourite channel and what is on it', (tester) async {
    await withApp(tester, (app) async {
      await app.settle(tester);
      expect(find.text('Your channels, live'), findsOneWidget);
      expect(find.widgetWithText(ChannelCard, 'Channel 1'), findsOneWidget);
      expect(find.text('The match'), findsOneWidget);
      expect(find.textContaining('Living room, expires: —'), findsOneWidget);
    });
  });

  testWidgets('a tab has no back button, a page opened over the menu has', (tester) async {
    await withApp(tester, (app) async {
      await tester.tap(find.text('Movies').first);
      await app.settle(tester);
      expect(find.byTooltip('Back'), findsNothing);

      await tester.tap(find.text('Settings'));
      await app.settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await app.settle(tester);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('A film'), findsWidgets);
    });
  });

  testWidgets('leaving live TV takes it down, with the stream its preview holds',
      (tester) async {
    await withApp(tester, (app) async {
      await tester.tap(find.text('Live TV').first);
      await app.settle(tester);
      expect(find.byType(LiveScreen), findsOneWidget);
      await tester.tap(find.text('Home'));
      await app.settle(tester);
      expect(find.byType(LiveScreen, skipOffstage: false), findsNothing);
    });
  });

  testWidgets('choosing a card shows its guide beside the wall', (tester) async {
    await withApp(tester, (app) async {
      await tester.tap(find.text('Live TV').first);
      await app.settle(tester);
      expect(find.byType(ChannelCard), findsNWidgets(4));
      await tester.tap(find.widgetWithText(ChannelCard, 'Channel 1'));
      await app.settle(tester);
      expect(find.text('On this channel'), findsOneWidget);
      expect(find.textContaining('Channel 1, until'), findsOneWidget);
      expect(find.text('Watch'), findsOneWidget);
    });
  });

  testWidgets('a category with no room for a chip is reached from the full list',
      (tester) async {
    await withApp(tester, categories: 40, (app) async {
      await tester.tap(find.text('Live TV').first);
      await app.settle(tester);
      expect(find.text('Category 4'), findsNothing);
      await tester.tap(find.text('All categories'));
      await app.settle(tester);
      await tester.tap(find.text('Category 4'));
      await app.settle(tester);
      // Now a chip itself, with only its own channel on the wall.
      expect(find.text('Category 4'), findsOneWidget);
      expect(find.byType(ChannelCard), findsOneWidget);
      expect(find.widgetWithText(ChannelCard, 'Channel 4'), findsOneWidget);
    });
  });
}
