import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/features/player/player_window_controls.dart';

/// The player covers the app's own title bar, so its top bar has to carry the
/// window buttons the title bar would otherwise show.
void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: Row(children: [child])),
  );

  testWidgets('offers maximise beside minimise and close', (tester) async {
    var maximised = 0;
    await tester.pumpWidget(
      host(
        PlayerWindowControls(
          maximized: false,
          onToggleMaximize: () => maximised++,
          onMinimize: () {},
          onClose: () {},
        ),
      ),
    );

    expect(find.byTooltip('Maximise'), findsOneWidget);
    await tester.tap(find.byTooltip('Maximise'));
    expect(maximised, 1);
  });

  testWidgets('shows restore while the window is maximised', (tester) async {
    await tester.pumpWidget(
      host(
        PlayerWindowControls(
          maximized: true,
          onToggleMaximize: () {},
          onMinimize: () {},
          onClose: () {},
        ),
      ),
    );

    expect(find.byTooltip('Restore'), findsOneWidget);
    expect(find.byTooltip('Maximise'), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
  });
}
