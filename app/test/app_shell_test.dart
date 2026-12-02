import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/features/shell/app_shell.dart';

void main() {
  testWidgets('tabs are built on first visit and switch', (tester) async {
    final built = <int>[];

    Widget page(int index) {
      built.add(index);
      return Text('page $index');
    }

    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          builders: [
            (_) => page(0),
            (_) => page(1),
            (_) => page(2),
            (_) => page(3),
          ],
        ),
      ),
    );

    expect(find.text('page 0'), findsOneWidget);
    expect(built, [0], reason: 'only the visible tab is built at launch');

    await tester.tap(find.text('Live'));
    await tester.pump();

    expect(find.text('page 1'), findsOneWidget);
    expect(built, [0, 1], reason: 'the second tab builds when first opened');
    expect(find.text('page 2'), findsNothing);

    await tester.tap(find.text('Series'));
    await tester.pump();

    expect(find.text('page 3'), findsOneWidget);
    expect(built, [0, 1, 3]);
  });

  testWidgets('starts on a requested tab', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(
          initialIndex: 2,
          builders: [
            (_) => const Text('page 0'),
            (_) => const Text('page 1'),
            (_) => const Text('page 2'),
            (_) => const Text('page 3'),
          ],
        ),
      ),
    );

    expect(find.text('page 2'), findsOneWidget);
  });
}
