import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/home/home_content.dart';

void main() {
  const movie = Movie(streamId: 1, name: 'A Voz de Deus', icon: '');
  const otherMovie = Movie(streamId: 2, name: 'Hot Wheels', icon: '');
  const series = Series(seriesId: 7, name: 'The Chosen', cover: '');

  final progress = WatchProgress(
    id: '1',
    kind: 'movie',
    title: 'A Voz de Deus',
    position: const Duration(minutes: 42),
    duration: const Duration(minutes: 100),
    updatedAt: DateTime(2026, 12, 1),
  );

  Widget host({
    List<WatchProgress> progress = const [],
    List<Movie> movies = const [],
    List<Series> series = const [],
    ValueChanged<WatchProgress>? onProgress,
    ValueChanged<Movie>? onMovie,
    ValueChanged<Series>? onSeries,
  }) =>
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(411, 911)),
          child: Scaffold(
            body: HomeContent(
              progress: progress,
              movies: movies,
              series: series,
              onProgress: onProgress ?? (_) {},
              onMovie: onMovie ?? (_) {},
              onSeries: onSeries ?? (_) {},
            ),
          ),
        ),
      );

  testWidgets('the hero is the current film and the shelves list the rest', (tester) async {
    var openedMovie = false;
    await tester.pumpWidget(host(
      progress: [progress],
      movies: const [movie, otherMovie],
      series: const [series],
      onMovie: (_) => openedMovie = true,
    ));

    expect(find.text('A Voz de Deus'), findsWidgets);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    expect(find.text('Series'), findsOneWidget);
    expect(find.text('The Chosen'), findsOneWidget);

    await tester.tap(find.text('Hot Wheels'));
    expect(openedMovie, isTrue);
  });

  testWidgets('without progress the hero is the first film', (tester) async {
    await tester.pumpWidget(host(movies: const [movie, otherMovie]));

    expect(find.text('A Voz de Deus'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    expect(find.text('Watch'), findsOneWidget);
  });
}
