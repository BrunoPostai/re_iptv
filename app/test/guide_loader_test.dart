import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/features/live/guide_loader.dart';

/// A wall of cards must not turn into a burst of requests at the panel.
void main() {
  late List<int> asked;
  late GuideLoader loader;
  final program =
      EpgProgram(title: 'News', start: DateTime(2027), end: DateTime(2027, 1, 1, 1));

  GuideLoader make(Duration answer) => GuideLoader(
        (id) async {
          asked.add(id);
          await Future<void>.delayed(answer);
          return [program];
        },
        settle: const Duration(milliseconds: 500),
        gap: const Duration(milliseconds: 400),
      );

  setUp(() => asked = []);

  testWidgets('asks for one channel at a time', (tester) async {
    loader = make(const Duration(milliseconds: 100));
    for (var id = 1; id <= 3; id++) {
      loader.want(id);
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(asked, [1]);
    expect(loader.guide(1).value, isNull);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(asked, [1, 2, 3]);
    expect(loader.guide(3).value, [program]);
    loader.dispose();
  });

  testWidgets('a card scrolled past costs nothing', (tester) async {
    loader = make(Duration.zero);
    loader
      ..want(1)
      ..want(2)
      ..release(1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(asked, [2]);
    loader.dispose();
  });

  testWidgets('a failed request reads as no guide, and the rest go on', (tester) async {
    loader = GuideLoader((id) async {
      if (id == 1) throw StateError('down');
      return [program];
    });
    loader
      ..want(1)
      ..want(2);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(loader.guide(1).value, isEmpty);
    expect(loader.guide(2).value, [program]);
    loader.dispose();
  });

  testWidgets('an answer that arrives after the screen has gone is dropped', (tester) async {
    loader = make(const Duration(seconds: 1))..want(1);
    await tester.pump(const Duration(milliseconds: 500));
    loader.dispose();
    await tester.pump(const Duration(seconds: 2));
    expect(asked, [1]);
  });
}
