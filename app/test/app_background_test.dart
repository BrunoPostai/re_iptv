import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/widgets/common.dart';

/// The keyboard covers the navigation bar, so opening it takes the bottom
/// safe-area inset away. That must not change what the screen is made of:
/// replacing the subtree is what dropped the search field's focus and made the
/// keyboard close as it opened.
void main() {
  testWidgets('losing the bottom inset to the keyboard keeps the field alive', (tester) async {
    Widget screen(double bottom) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(400, 800),
              padding: EdgeInsets.only(bottom: bottom),
            ),
            child: AppBackground(
              image: '',
              child: Scaffold(
                body: Center(child: TextField()),
              ),
            ),
          ),
        );

    await tester.pumpWidget(screen(24));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'movie');
    await tester.pump();

    expect(tester.testTextInput.isVisible, isTrue);

    // The keyboard is up: MediaQuery.padding has lost the navigation bar inset.
    await tester.pumpWidget(screen(0));
    await tester.pump();

    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: 'the keyboard must not close as it opens',
    );
    expect(
      find.text('movie'),
      findsOneWidget,
      reason: 'the field must not be rebuilt out from under the keyboard',
    );
  });
}
