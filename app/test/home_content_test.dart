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
    expect(find.text('58 min left'), findsOneWidget);
    expect(find.text('Movies'), findsOneWidget);
    await tester.ensureVisible(find.text('Hot Wheels'));
    await tester.pump();
    await tester.tap(find.text('Hot Wheels'));
    expect(openedMovie, isTrue);

    await tester.scrollUntilVisible(
      find.text('The Chosen'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Series'), findsOneWidget);
  });

  testWidgets('without progress the hero is the first film', (tester) async {
    await tester.pumpWidget(host(movies: const [movie, otherMovie]));

    expect(find.text('A Voz de Deus'), findsOneWidget);
    expect(find.text('Resume'), findsNothing);
    expect(find.text('See details'), findsOneWidget);
  });

  testWidgets('a film in the hero resumes, or opens its page', (tester) async {
    final played = <bool>[];
    WatchProgress? opened;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(1280, 760)),
        child: Scaffold(
          body: HomeContent(
            progress: [progress],
            movies: const [movie],
            series: const [],
            onPlay: ({required resume}) => played.add(resume),
            onProgress: (item) => opened = item,
            onMovie: (_) {},
            onSeries: (_) {},
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Resume'));
    await tester.tap(find.text('From the start'));
    expect(played, [true, false]);
    await tester.tap(find.text('Details'));
    expect(opened, progress);
  });

  testWidgets('the largest text size still fits', (tester) async {
    for (final size in const [Size(411, 911), Size(1280, 760)]) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: const TextScaler.linear(2)),
          child: Scaffold(
            body: HomeContent(
              progress: [progress],
              movies: const [movie, otherMovie],
              series: const [series],
              plot: 'A long line about the film. ' * 8,
              onPlay: ({required resume}) {},
              onProgress: (_) {},
              onMovie: (_) {},
              onSeries: (_) {},
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
