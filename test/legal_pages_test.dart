import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/legal_pages.dart';

void main() {
  test('public legal pages match the in-app text', () {
    for (final MapEntry(key: path, value: html) in renderLegalPages().entries) {
      final file = File(path);
      expect(
        file.existsSync() && file.readAsStringSync() == html,
        isTrue,
        reason: '$path is out of date. Run: dart run tool/legal_pages.dart',
      );
    }
  });
}
