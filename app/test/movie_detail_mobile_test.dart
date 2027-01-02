import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/movies/movie_detail_screen.dart';

void main() {
  const plot = 'Duas crianças pregadoras buscam o caminho para uma vida melhor '
      'por meio da fé. Daniel Pentecoste foi o pregador infantil mais famoso do '
      'Brasil, mas conforme cresce enfrenta a frustração de um futuro incerto. '
      'João Vitor está no auge, com um milhão de seguidores. Entre lives e '
      'smartphones, prega para multidões. O filme revela as infâncias escondidas '
      'sob a construção de duas figuras públicas, oferecendo uma reflexão sobre '
      'um Brasil em transformação, em que política e religião frequentemente se '
      'confundem.';

  const movie = Movie(
    streamId: 7,
    name: 'A Voz de Deus (2026)',
    icon: '',
    genre: 'Documentário',
    plot: plot,
    cast: 'Daniel Pentecoste, João Vitor Ota',
    releaseDate: '2026-04-16',
    duration: '01:24:24',
    containerExtension: 'mkv',
    youtubeTrailer: 'abc123',
  );

  Widget host() => MaterialApp(
        home: Scaffold(
          body: MovieDetailBody(
            movie: movie,
            favorite: false,
            progress: null,
            onPlay: ({required resume}) {},
            onToggleFavorite: () {},
            onTrailer: () {},
          ),
        ),
      );

  void phoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2392);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('genre sits between the title and the plot', (tester) async {
    phoneSize(tester);
    await tester.pumpWidget(host());

    final title = find.text(movie.name);
    final genre = find.text(movie.genre);
    final plotText = find.text(plot);

    expect(genre, findsOneWidget, reason: 'the genre must not be repeated');
    expect(
      tester.getTopLeft(genre).dy,
      greaterThan(tester.getBottomLeft(title).dy),
    );
    expect(
      tester.getTopLeft(plotText).dy,
      greaterThan(tester.getTopLeft(genre).dy),
    );

    expect(tester.widget<Text>(plotText).style?.fontSize, greaterThanOrEqualTo(15));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long plot scrolls until the trailer is reachable', (tester) async {
    phoneSize(tester);
    await tester.pumpWidget(host());

    final trailer = find.text('Watch trailer');
    expect(trailer, findsOneWidget);

    await tester.scrollUntilVisible(
      trailer,
      400,
      scrollable: find.byType(Scrollable).first,
    );

    final top = tester.getTopLeft(trailer).dy;
    expect(top, greaterThanOrEqualTo(0));
    expect(
      top,
      lessThan(tester.view.physicalSize.height / tester.view.devicePixelRatio),
    );
  });

  testWidgets('the largest text size still fits', (tester) async {
    tester.view.physicalSize = const Size(1280, 890);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in const [Size(411, 890), Size(1024, 600), Size(1280, 760)]) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: const TextScaler.linear(2)),
          child: Center(
            child: SizedBox.fromSize(
              size: size,
              child: Scaffold(
                body: MovieDetailBody(
                  movie: movie,
                  favorite: false,
                  progress: WatchProgress(
                    id: '7',
                    kind: 'movie',
                    title: movie.name,
                    position: const Duration(minutes: 30),
                    duration: const Duration(minutes: 84),
                    updatedAt: DateTime(2026),
                  ),
                  onPlay: ({required resume}) {},
                  onToggleFavorite: () {},
                  onTrailer: () {},
                ),
              ),
            ),
          ),
        ),
      ));
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
