import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/blocs/settings_bloc.dart';
import 'package:re_iptv/core/utils/formatters.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/features/live/live_screen.dart';
import 'package:re_iptv/features/replay/replay_screen.dart';
import 'package:re_iptv/features/settings/settings_screen.dart';
import 'package:re_iptv/widgets/channel_card.dart';
import 'package:re_iptv/widgets/pill_button.dart';

import 'support/sample_app.dart';

/// The screens moved to the shelves layout, on a phone and in a window.
void main() {
  const phone = Size(411, 890);
  const window = Size(1024, 600);
  late SampleApp app;

  EpgProgram programme(String title, int from, int to) {
    final now = DateTime.now();
    return EpgProgram(
      title: title,
      start: now.add(Duration(minutes: from)),
      end: now.add(Duration(minutes: to)),
    );
  }

  Future<void> start(WidgetTester tester) async {
    await tester.runAsync(() async {
      app = await SampleApp.start(
        channels: const [
          Channel(streamId: 1, name: 'City TV', categoryId: '1', hasArchive: true, archiveDuration: 3),
          Channel(streamId: 2, name: 'News 24', categoryId: '1'),
        ],
        guides: {
          1: [programme('Evening News', -30, 30), programme('Late Film', 30, 120)],
        },
      );
    });
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(app.stop);
  }

  testWidgets("a phone's channel list says what is on, and a tap opens the strip", (tester) async {
    await start(tester);
    await app.show(tester, const LiveScreen(), size: phone);
    await app.settle(tester);

    expect(find.text('Evening News'), findsOneWidget);
    expect(find.text('Watch'), findsNothing);

    await tester.tap(find.byType(ChannelCard).first);
    await app.settle(tester);
    expect(find.widgetWithText(PillButton, 'Watch'), findsOneWidget);
    expect(find.text('Then Late Film'), findsOneWidget);

    await tester.tap(find.byTooltip('On this channel'));
    await app.settle(tester);
    expect(find.text('Late Film'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  for (final (name, size) in [('phone', phone), ('window', window)]) {
    testWidgets('replay offers what has started and nothing later, $name', (tester) async {
      await start(tester);
      await app.show(tester, const ReplayScreen(), size: size);
      await app.settle(tester);

      expect(find.text('City TV'), findsOneWidget);
      expect(find.text('News 24'), findsNothing, reason: 'it keeps nothing to replay');

      await tester.tap(find.text('City TV'));
      await app.settle(tester);
      expect(find.text('Evening News'), findsOneWidget);
      expect(find.text('Late Film'), findsNothing);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('settings fit with larger text, $name', (tester) async {
      await start(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.show(tester, const SettingsScreen(), size: size);

      expect(find.text('Appearance'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });
  }

  testWidgets('a locked channel keeps its programme to itself', (tester) async {
    await start(tester);
    app.settings
      ..add(const PinChanged('1234'))
      ..add(const CategoryVisibilityToggled(ContentKind.live, '1'));
    await app.show(tester, const LiveScreen(), size: phone);
    await app.settle(tester);

    expect(find.text('Evening News'), findsNothing);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  test('an episode kept on the device still has its picture and length', () {
    const episode = Episode(
      id: '9',
      episodeNum: 1,
      season: 2,
      plot: 'It begins.',
      duration: '00:48:00',
      image: 'http://tv.example/1.jpg',
    );
    final kept = Episode.fromJson(episode.toJson(), season: 2);

    expect(kept.image, episode.image);
    expect(kept.duration, episode.duration);
    expect(kept.plot, episode.plot);
  });

  test('a length is written the way it is said', () {
    expect(formatLength('02:06:00'), '2h 6m');
    expect(formatLength('02:00:00'), '2h');
    expect(formatLength('95 min'), '95 min');
    expect(formatMinutes(45), '45m');
  });
}
