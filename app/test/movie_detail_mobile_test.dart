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
          body: MovieDetailMobileBody(
            movie: movie,
            favorite: false,
            progress: null,
            onPlay: () {},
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
    final plotLabel = find.text('PLOT');

    expect(genre, findsOneWidget, reason: 'the genre must not be repeated');
    expect(
      tester.getTopLeft(genre).dy,
      greaterThan(tester.getBottomLeft(title).dy),
    );
    expect(
      tester.getTopLeft(plotLabel).dy,
      greaterThan(tester.getTopLeft(genre).dy),
    );

    expect(tester.widget<Text>(title).style?.fontSize, 28);
    expect(tester.widget<Text>(find.text(plot)).style?.fontSize, 15);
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
}
