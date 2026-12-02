import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/features/shell/more_menu.dart';

void main() {
  testWidgets('the more menu reports the chosen destination', (tester) async {
    MoreDestination? choice;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                choice = await showMoreMenu(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Replay'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Replay'));
    await tester.pumpAndSettle();

    expect(choice, MoreDestination.replay);
  });
}
