import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// UTF-8 punctuation that was read as code page 437 or 1252 and saved again
/// compiles without a warning and is shown to the user as it stands. The home
/// screen showed three such characters where a missing expiry date gets a dash.
void main() {
  test('no source or language file holds garbled punctuation', () {
    // Escaped, so that this file does not match itself: the first two characters
    // of a dash, quote or ellipsis in code page 437, then in code page 1252.
    final garbled = RegExp('\u0393\u00C7|\u00E2\u20AC');
    final found = <String>[];
    for (final root in ['lib', 'assets/languages']) {
      for (final file in Directory(root).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') && !file.path.endsWith('.json')) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (garbled.hasMatch(lines[i])) found.add('${file.path}:${i + 1}');
        }
      }
    }
    expect(found, isEmpty);
  });
}
