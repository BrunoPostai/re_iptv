import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/widgets/title_bar.dart';

void main() {
  testWidgets('a title bar menu replaces the back button', (tester) async {
    var opened = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(appBar: AppTitleBar(onMenu: () => opened++)),
      ),
    );

    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_ios_new), findsNothing);

    await tester.tap(find.byTooltip('More'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, 1);
  });
}
