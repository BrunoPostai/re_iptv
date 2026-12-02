import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_iptv/widgets/common.dart';

void main() {
  testWidgets('a large accent button is tall enough to tap', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AccentButton(label: 'Play', icon: Icons.play_arrow, large: true),
        ),
      ),
    );

    final buttonSize = tester.getSize(find.byType(ElevatedButton));
    expect(buttonSize.height, greaterThanOrEqualTo(50));

    final label = tester.widget<Text>(find.text('Play'));
    expect(label.style?.fontSize, 16);
  });
}
