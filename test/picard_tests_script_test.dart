/// The contract of tool/picard_tests.sh: PICARD_TESTS filtering with stub dart
/// and swift, and the results file every run writes.
library;

import 'dart:io';

import 'package:test/test.dart';

Directory _tmp() {
  final d = Directory.systemTemp.createTempSync('picardtests');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

void _exec(Directory bin, String name, String body) {
  final f = File('${bin.path}/$name')..writeAsStringSync('#!/bin/sh\n$body\n');
  Process.runSync('chmod', ['+x', f.path]);
}

/// A stub `dart` that logs its args, one invocation per line, and (with
/// [report]) writes a JSON report of one test to the `--file-reporter` path.
/// A stub `swift` prints [swiftLog] and exits with [swiftExit].
String _stubBin(Directory dir,
    {int exitCode = 0, bool report = true, String swiftLog = '', int swiftExit = 0}) {
  final bin = Directory('${dir.path}/bin')..createSync();
  final result = exitCode == 0 ? 'success' : 'error';
  final write = report
      ? 'for a in "\$@"; do case "\$a" in json:*) f="\${a#json:}"; '
          '{ echo \'{"type":"suite","suite":{"id":0,"path":"test/crypto_test.dart"}}\'; '
          'echo \'{"type":"testStart","test":{"id":1,"name":"a group works","suiteID":0}}\'; '
          'echo \'{"type":"testDone","testID":1,"result":"$result","hidden":false,"skipped":false}\'; '
          '} > "\$f";; esac; done\n'
      : '';
  _exec(bin, 'dart',
      'echo "\$*" >> "${dir.path}/calls.log"\n$write exit $exitCode');
  File('${dir.path}/swift.out').writeAsStringSync(swiftLog);
  _exec(bin, 'swift',
      'echo swift >> "${dir.path}/calls.log"\ncat "${dir.path}/swift.out"\nexit $swiftExit');
  return bin.path;
}

String _results(Directory tmp) {
  final f = File('${tmp.path}/logs/picard-results.tsv');
  return f.existsSync() ? f.readAsStringSync() : '<no results file>';
}

ProcessResult _run(Directory tmp, String? tests,
    {int dartExit = 0,
    bool report = true,
    String swiftLog = '',
    int swiftExit = 0,
    String mode = 'test'}) {
  final bin = _stubBin(tmp,
      exitCode: dartExit,
      report: report,
      swiftLog: swiftLog,
      swiftExit: swiftExit);
  return Process.runSync('bash', ['tool/picard_tests.sh', mode],
      environment: {
        'PATH': '$bin:/usr/bin:/bin',
        'PICARD_LOG_DIR': '${tmp.path}/logs',
        'PICARD_TESTS': ?tests,
      },
      includeParentEnvironment: false);
}

List<String> _calls(Directory tmp) {
  final f = File('${tmp.path}/calls.log');
  return f.existsSync() ? f.readAsLinesSync() : [];
}

const _swiftFile =
    'native/ios/IdentityCrypto/Tests/IdentityCryptoTests/NativeCryptoTests.swift';
final _kt = Process.runSync(
        'find', ['native/android/crypto/src/androidTest', '-name', '*.kt'])
    .stdout
    .toString()
    .trim()
    .split('\n')
    .first;

void main() {
  test('runs only the named files and names, trimming spaces after ::', () {
    final tmp = _tmp();
    final r = _run(
        tmp,
        'test/crypto_test.dart\n'
        'test/identity_test.dart::   some test name  \n'
        '\n');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final calls = _calls(tmp);
    expect(calls, hasLength(2));
    expect(calls[0],
        startsWith('test test/crypto_test.dart --file-reporter json:'));
    expect(
        calls[1],
        startsWith('test test/identity_test.dart --plain-name some test name '
            '--file-reporter json:'));
  });

  test('writes a results line for the Dart tests that ran', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(_results(tmp), 'passed\ttest/crypto_test.dart\ta group works\n');
  });

  test('a failed test still gets its line, and the run exits non-zero', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart', dartExit: 1);
    expect(r.exitCode, isNot(0));
    expect(_results(tmp), 'failed\ttest/crypto_test.dart\ta group works\n');
  });

  test('a dart that dies without a report: the listed test did not run', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart::a group', dartExit: 1, report: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_results(tmp), 'did not run\ttest/crypto_test.dart\ta group\n');
  });

  test('a failed entry does not stop the next one from running', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart\ntest/identity_test.dart',
        dartExit: 1);
    expect(r.exitCode, isNot(0));
    expect(_calls(tmp), hasLength(2));
  });

  test('prints the part lines, in order', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart');
    final out = r.stdout.toString();
    expect(out, contains('picard part: test\n'));
    expect(out.indexOf('picard part: test\n'),
        lessThan(out.indexOf('picard part: test-swift')));
  });

  test('a listed Swift test file runs the Swift tests and is reported', () {
    final tmp = _tmp();
    final r = _run(tmp, _swiftFile,
        swiftLog: "Test Case 'NativeCryptoTests.testBoxEncryptDecryptRoundTrip' "
            'passed (0.1 seconds)\n'
            "Test Case 'NativeCryptoTests.testDeriveSharedKeyIsSymmetric' "
            'failed (0.1 seconds)',
        swiftExit: 1);
    expect(r.exitCode, isNot(0), reason: '${r.stdout}${r.stderr}');
    expect(r.stdout.toString(), isNot(contains('is not a test file')));
    expect(_calls(tmp), ['swift']);
    expect(
        _results(tmp),
        'passed\t$_swiftFile\tNativeCryptoTests/testBoxEncryptDecryptRoundTrip\n'
        'failed\t$_swiftFile\tNativeCryptoTests/testDeriveSharedKeyIsSymmetric\n');
  });

  test('a Swift entry with a name runs the whole suite, once', () {
    final tmp = _tmp();
    final r = _run(tmp, '$_swiftFile::NativeCryptoTests/testNothing\n$_swiftFile',
        swiftLog: "Test Case 'NativeCryptoTests.testOther' passed (0.1 seconds)");
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(_calls(tmp), ['swift']);
    expect(_results(tmp), contains('did not run\t$_swiftFile\tNativeCryptoTests/testNothing'));
  });

  test('an Android test file is left to test-android: did not run here', () {
    final tmp = _tmp();
    final r = _run(tmp, '$_kt::CryptoVectorsAndroidTest.x');
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout.toString(), isNot(contains('FAIL:')));
    expect(_calls(tmp), isEmpty);
    expect(_results(tmp), 'did not run\t$_kt\tCryptoVectorsAndroidTest.x\n');
  });

  test('android mode: listed Android tests without devices get a line', () {
    final tmp = _tmp();
    final r = _run(tmp, '$_kt::CryptoVectorsAndroidTest.x', mode: 'android');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_results(tmp), 'did not run\t$_kt\tCryptoVectorsAndroidTest.x\n');
    expect(_calls(tmp), isEmpty);
  });

  test('FAIL: for a file that does not exist, running nothing', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/nope_test.dart');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_calls(tmp), isEmpty);
  });

  test('FAIL: for an entry that no target runs', () {
    final tmp = _tmp();
    final r = _run(tmp, 'README.md');
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
    expect(_calls(tmp), isEmpty);
  });

  test('a bad entry after a valid one fails before anything runs', () {
    final tmp = _tmp();
    final r = _run(tmp, 'test/crypto_test.dart\nREADME.md');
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
