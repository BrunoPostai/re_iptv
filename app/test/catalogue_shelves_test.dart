import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/features/content/catalogue_shelves.dart';

void main() {
  const action = Category(id: '1', name: 'Action');
  const comedy = Category(id: '2', name: 'Comedy');
  const movieA = Movie(streamId: 1, name: 'A Voz de Deus', categoryId: '1', icon: '');
  const movieB = Movie(streamId: 2, name: 'Hot Wheels', categoryId: '2', icon: '');
  const series = Series(seriesId: 3, name: 'The Chosen', categoryId: '1', cover: '');

  final progress = WatchProgress(
    id: '1',
    kind: 'movie',
    title: 'A Voz de Deus',
    position: const Duration(minutes: 40),
    duration: const Duration(minutes: 100),
    updatedAt: DateTime(2026, 12, 2),
  );

  Widget host({
    required ValueChanged<Movie> onMovie,
    required ValueChanged<Category> onSeeAll,
  }) =>
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(411, 911)),
          child: Scaffold(
            body: CatalogueShelves(
              kind: ContentKind.movie,
              categories: const [action, comedy],
              movies: const [movieA, movieB],
              series: const [series],
              progress: [progress],
              onMovie: onMovie,
              onSeries: (_) {},
              onSeeAll: onSeeAll,
            ),
          ),
        ),
      );

  testWidgets('shows continue watching and one shelf per category', (tester) async {
    tester.view.physicalSize = const Size(1080, 2392);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var opened = '';
    var seeAll = '';

    await tester.pumpWidget(host(
      onMovie: (movie) => opened = movie.name,
      onSeeAll: (category) => seeAll = category.name,
    ));

    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);
    expect(find.text('See all'), findsNWidgets(2));

    await tester.tap(find.text('Hot Wheels'));
    expect(opened, 'Hot Wheels');

    await tester.tap(find.text('See all').first);
    expect(seeAll, 'Action');
  });
}
