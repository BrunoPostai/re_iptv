import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/widgets/pill_button.dart';

void main() {
  testWidgets('a button is tall enough to tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PillButton(
              label: 'Play',
              icon: Icons.play_arrow,
              primary: true,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(PillButton)).height, greaterThanOrEqualTo(48));
  });
}
