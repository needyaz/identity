/// The contract of tool/picard_tests.sh: PICARD_TESTS filtering with stub dart.
library;

import 'dart:io';

import 'package:test/test.dart';

Directory _tmp() {
  final d = Directory.systemTemp.createTempSync('picardtests');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

/// A stub `dart` that logs its args, one invocation per line.
String _stubBin(Directory dir, {int exitCode = 0}) {
  final bin = Directory('${dir.path}/bin')..createSync();
  final f = File('${bin.path}/dart')
    ..writeAsStringSync('#!/bin/sh\necho "\$*" >> "${dir.path}/calls.log"\n'
        'exit $exitCode\n');
  Process.runSync('chmod', ['+x', f.path]);
  return bin.path;
}

ProcessResult _run(Directory tmp, String? tests, {int dartExit = 0}) {
  final bin = _stubBin(tmp, exitCode: dartExit);
  return Process.runSync('bash', ['tool/picard_tests.sh'],
      environment: {
        'PATH': '$bin:/usr/bin:/bin',
        'PICARD_TESTS': ?tests,
      },
      includeParentEnvironment: false);
}

List<String> _calls(Directory tmp) {
  final f = File('${tmp.path}/calls.log');
  return f.existsSync() ? f.readAsLinesSync() : [];
}

void main() {
  test('runs only the named files and names, trimming spaces after ::', () {
    final tmp = _tmp();
    final r = _run(
        tmp,
        'test/crypto_test.dart\n'
        'test/identity_test.dart::   some test name  \n'
        '\n');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(_calls(tmp), [
      'test test/crypto_test.dart',
      'test test/identity_test.dart --plain-name some test name',
    ]);
  });

  test('FAIL: for a file that does not exist, running nothing', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/nope_test.dart');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_calls(tmp), isEmpty);
  });

  test('FAIL: for an entry outside test/, even after a valid one', () {
    final tmp = _tmp();
    final r = _run(tmp, 'native/ios/Foo.swift');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_calls(tmp), isEmpty);
  });

  test('a bad entry after a valid one fails before anything runs', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart\nnative/ios/Foo.swift');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_calls(tmp), isEmpty);
  });

  test('FAIL: when only blank entries are given', () {
    final tmp = _tmp();
    final r = _run(tmp, '\n  \n');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
  });

  test('FAIL: when dart test fails or matches nothing', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart::x', dartExit: 1);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
  });

  test('Makefile test and test-android route through the helper', () {
    final mk = File('Makefile').readAsStringSync();
    expect(RegExp(r'PICARD_TESTS[^\n]*picard_tests\.sh').allMatches(mk).length,
        greaterThanOrEqualTo(2));
  });
}
