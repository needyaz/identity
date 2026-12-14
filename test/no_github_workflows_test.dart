/// GitHub Actions is not used: Picard runs the checks through the Makefile.
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('no GitHub Actions workflow files remain', () {
    final dir = Directory('.github/workflows');
    final files = dir.existsSync()
        ? dir.listSync(recursive: true).whereType<File>().toList()
        : <File>[];
    expect(files, isEmpty);
  });

  test('README and Makefile do not point at a workflow', () {
    for (final f in ['README.md', 'Makefile']) {
      final text = File(f).readAsStringSync();
      expect(text, isNot(contains('.github/workflows')), reason: f);
      expect(text, isNot(contains('actions/workflows')), reason: f);
    }
  });
}
