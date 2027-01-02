import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/search/search_landing.dart';
import 'package:re_iptv/features/search/search_results.dart';

void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2392);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('the landing shows recent queries and browse entries', (tester) async {
    phone(tester);
    var recent = '';
    var browsed = '';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchLanding(
            recent: const ['god', 'natal'],
            channelCount: 12,
            movieCount: 7,
            seriesCount: 3,
            onRecent: (query) => recent = query,
            onChannels: () => browsed = 'channels',
            onMovies: () => browsed = 'movies',
            onSeries: () => browsed = 'series',
          ),
        ),
      ),
    );

    expect(find.text('god'), findsOneWidget);
    expect(find.text('natal'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('7 films'), findsOneWidget);

    await tester.tap(find.text('god'));
    expect(recent, 'god');

    await tester.tap(find.text('Movies'));
    expect(browsed, 'movies');
  });

  testWidgets('results are grouped by kind', (tester) async {
    phone(tester);
    var opened = '';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchResults(
            channels: const [Channel(num: 12, name: 'God TV', streamId: 1)],
            movies: const [Movie(streamId: 2, name: 'A Voz de Deus')],
            series: const [Series(seriesId: 3, name: 'The Chosen')],
            onChannel: (_) => opened = 'channel',
            onMovie: (_) => opened = 'movie',
            onSeries: (_) => opened = 'series',
          ),
        ),
      ),
    );

    expect(find.text('Live TV, 1 found'), findsOneWidget);
    expect(find.text('Movies, 1 found'), findsOneWidget);
    expect(find.text('Series, 1 found'), findsOneWidget);
    expect(find.text('A Voz de Deus'), findsOneWidget);
    expect(find.text('The Chosen'), findsOneWidget);

    await tester.ensureVisible(find.text('A Voz de Deus'));
    await tester.tap(find.text('A Voz de Deus'));
    expect(opened, 'movie');
  });
}
