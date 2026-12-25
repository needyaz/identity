/// make test-swift and the parts of make test: the results file, with a stub swift.
library;

import 'dart:io';

import 'package:test/test.dart';

Directory _tmp() {
  final d = Directory.systemTemp.createTempSync('makeresults');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

const _swiftFile =
    'native/ios/IdentityCrypto/Tests/IdentityCryptoTests/NativeCryptoTests.swift';

ProcessResult _makeSwift(Directory tmp, String log, int exit,
    {String? tests, String? tmpdir, String stub = ''}) {
  final bin = Directory('${tmp.path}/bin')..createSync();
  File('${tmp.path}/swift.out').writeAsStringSync(log);
  final f = File('${bin.path}/swift')
    ..writeAsStringSync(
        '#!/bin/sh\n$stub\ncat "${tmp.path}/swift.out"\nexit $exit\n');
  Process.runSync('chmod', ['+x', f.path]);
  // PICARD_LOG_DIR is set to the temp folder: the stub's made-up results must
  // never reach the real results file.
  return Process.runSync('make', ['test-swift'],
      environment: {
        'PATH': '${bin.path}:/usr/bin:/bin',
        'PICARD_LOG_DIR': '${tmp.path}/logs',
        'PICARD_TESTS': ?tests,
        'TMPDIR': ?tmpdir,
      },
      includeParentEnvironment: false);
}

String _results(Directory tmp) {
  final f = File('${tmp.path}/logs/picard-results.tsv');
  return f.existsSync() ? f.readAsStringSync() : '<no results file>';
}

void main() {
  test('make test-swift writes the results file', () {
    final tmp = _tmp();
    final r = _makeSwift(
        tmp, "Test Case 'NativeCryptoTests.testA' passed (0.1 seconds)", 0);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(_results(tmp), 'passed\t$_swiftFile\tNativeCryptoTests/testA\n');
  });

  test('make test-swift writes the lines also when a test fails, then fails', () {
    final tmp = _tmp();
    final r = _makeSwift(
        tmp,
        "Test Case 'NativeCryptoTests.testA' passed (0.1 seconds)\n"
        "Test Case 'NativeCryptoTests.testB' failed (0.1 seconds)",
        1);
    expect(r.exitCode, isNot(0));
    expect(_results(tmp),
        'passed\t$_swiftFile\tNativeCryptoTests/testA\n'
        'failed\t$_swiftFile\tNativeCryptoTests/testB\n');
  });

  test('make test-swift ignores the log of an earlier run', () {
    final tmp = _tmp();
    Directory('${tmp.path}/logs').createSync();
    File('${tmp.path}/logs/swift-test.log').writeAsStringSync(
        "Test Case 'NativeCryptoTests.testOld' passed (0.1 seconds)\n");
    final r = _makeSwift(tmp, '', 1);
    expect(r.exitCode, isNot(0));
    expect(_results(tmp), isNot(contains('testOld')));
  });

  test('a listed test the Swift run never reached is "did not run"', () {
    final tmp = _tmp();
    final r = _makeSwift(tmp, '', 1,
        tests: '$_swiftFile::NativeCryptoTests/testGone');
    expect(r.exitCode, isNot(0));
    expect(_results(tmp),
        'did not run\t$_swiftFile\tNativeCryptoTests/testGone\n');
  });

  test('a failed make test-swift says FAIL: and exits non-zero', () {
    final tmp = _tmp();
    final r = _makeSwift(tmp, '', 1);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
  });

  test('a TMPDIR that is not there is made before the tools run', () {
    final tmp = _tmp();
    final missing = '${tmp.path}/no/such/tmp';
    final r = _makeSwift(tmp, '', 0,
        tmpdir: missing, stub: '[ -d "\$TMPDIR" ] || exit 3');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(Directory(missing).existsSync(), isTrue);
  });

  test('make test prints both parts, and runs the next after a failed one', () {
    final mk = File('Makefile').readAsStringSync();
    final test = mk.substring(mk.indexOf('\ntest:'), mk.indexOf('\ntest-full:'));
    final a = test.indexOf('picard part: test"');
    final b = test.indexOf('picard part: test-swift');
    expect(a, greaterThan(0));
    expect(b, greaterThan(a));
    expect(test.indexOf(r'test-full ||'), inInclusiveRange(a, b));
    expect(test.indexOf(r'test-swift ||'), greaterThan(b));
  });
}
