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

ProcessResult _makeSwift(
  Directory tmp,
  String log,
  int exit, {
  String? tests,
  String? tmpdir,
  String stub = '',
}) {
  final bin = Directory('${tmp.path}/bin')..createSync();
  File('${tmp.path}/swift.out').writeAsStringSync(log);
  final f = File('${bin.path}/swift')
    ..writeAsStringSync(
      '#!/bin/sh\n$stub\ncat "${tmp.path}/swift.out"\nexit $exit\n',
    );
  Process.runSync('chmod', ['+x', f.path]);
  // PICARD_LOG_DIR is set to the temp folder: the stub's made-up results must
  // never reach the real results file.
  return Process.runSync(
    'make',
    ['test-swift'],
    environment: {
      'PATH': '${bin.path}:/usr/bin:/bin',
      'PICARD_LOG_DIR': '${tmp.path}/logs',
      'PICARD_TESTS': ?tests,
      'TMPDIR': ?tmpdir,
    },
    includeParentEnvironment: false,
  );
}

String _results(Directory tmp) {
  final f = File('${tmp.path}/logs/picard-results.tsv');
  return f.existsSync() ? f.readAsStringSync() : '<no results file>';
}

void main() {
  test('make test-swift writes the results file', () {
    final tmp = _tmp();
    final r = _makeSwift(
      tmp,
      "Test Case 'NativeCryptoTests.testA' passed (0.1 seconds)",
      0,
    );
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(_results(tmp), 'passed\t$_swiftFile\tNativeCryptoTests/testA\n');
  });

  test(
    'make test-swift writes the lines also when a test fails, then fails',
    () {
      final tmp = _tmp();
      final r = _makeSwift(
        tmp,
        "Test Case 'NativeCryptoTests.testA' passed (0.1 seconds)\n"
        "Test Case 'NativeCryptoTests.testB' failed (0.1 seconds)",
        1,
      );
      expect(r.exitCode, isNot(0));
      expect(
        _results(tmp),
        'passed\t$_swiftFile\tNativeCryptoTests/testA\n'
        'failed\t$_swiftFile\tNativeCryptoTests/testB\n',
      );
    },
  );

  test('make test-swift ignores the log of an earlier run', () {
    final tmp = _tmp();
    Directory('${tmp.path}/logs').createSync();
    File('${tmp.path}/logs/swift-test.log').writeAsStringSync(
      "Test Case 'NativeCryptoTests.testOld' passed (0.1 seconds)\n",
    );
    final r = _makeSwift(tmp, '', 1);
    expect(r.exitCode, isNot(0));
    expect(_results(tmp), isNot(contains('testOld')));
  });

  test('a listed test the Swift run never reached is "did not run"', () {
    final tmp = _tmp();
    final r = _makeSwift(
      tmp,
      '',
      1,
      tests: '$_swiftFile::NativeCryptoTests/testGone',
    );
    expect(r.exitCode, isNot(0));
    expect(
      _results(tmp),
      'did not run\t$_swiftFile\tNativeCryptoTests/testGone\n',
    );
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
    final r = _makeSwift(
      tmp,
      '',
      0,
      tmpdir: missing,
      stub: '[ -d "\$TMPDIR" ] || exit 3',
    );
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(Directory(missing).existsSync(), isTrue);
  });

  test('make test prints both parts, and runs the next after a failed one', () {
    final tmp = _tmp();
    final proj = _projectCopy(tmp);
    // dart fails, swift passes: both parts still run, the result is a failure.
    final r = _makeIn(proj, tmp, ['test'], dart: 'exit 1', swift: 'exit 0');
    final out = r.stdout.toString();
    expect(r.exitCode, isNot(0), reason: out);
    expect(out, contains('picard part: test\n'));
    expect(
      out.indexOf('picard part: test-swift'),
      greaterThan(out.indexOf('picard part: test\n')),
    );
    expect(out, contains('FAIL: test-full failed'));
    expect(out, isNot(contains('FAIL: test-swift failed')));
  });

  test(
    'make test-android runs gradle per device and reads fresh junit results',
    () {
      final tmp = _tmp();
      final proj = _projectCopy(tmp);
      final res =
          '${proj.path}/native/android/crypto/build/outputs/'
          'androidTest-results';
      Directory(res).createSync(recursive: true);
      File('$res/old.xml').writeAsStringSync(
        '<testsuite><testcase classname="a.OldTest" name="stale"/></testsuite>',
      );
      File('${proj.path}/native/android/gradlew')
        ..writeAsStringSync(
          '#!/bin/sh\n'
          'mkdir -p crypto/build/outputs/androidTest-results\n'
          'echo "<testsuite><testcase classname=\\"a.NewTest\\" name=\\"ok\\"/>'
          '</testsuite>" > crypto/build/outputs/androidTest-results/new-\$ANDROID_SERIAL.xml\n',
        )
        ..createSync();
      Process.runSync('chmod', ['+x', '${proj.path}/native/android/gradlew']);
      final adb = File('${tmp.path}/adb')
        ..writeAsStringSync(
          '#!/bin/sh\ncase "\$*" in *get-state*) echo device;; *) echo 1;; esac\n',
        );
      Process.runSync('chmod', ['+x', adb.path]);
      final r = _makeIn(
        proj,
        tmp,
        ['test-android'],
        env: {'PICARD_DEVICE_IDS': 'dev1', 'ADB': adb.path},
      );
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final results = File(
        '${tmp.path}/logs/picard-results.tsv',
      ).readAsStringSync();
      expect(results, contains('NewTest.ok'));
      expect(results, isNot(contains('stale')));
    },
  );
}

/// A copy of the Makefile and tool/ in a temp folder, so make can run for real
/// with stub tools and never touch the real project or results file.
Directory _projectCopy(Directory tmp) {
  final proj = Directory('${tmp.path}/proj')..createSync();
  File(
    '${proj.path}/Makefile',
  ).writeAsStringSync(File('Makefile').readAsStringSync());
  Process.runSync('cp', ['-R', 'tool', '${proj.path}/tool']);
  Directory('${proj.path}/native/android').createSync(recursive: true);
  Directory(
    '${proj.path}/native/ios/IdentityCrypto',
  ).createSync(recursive: true);
  // The vector check needs libsodium and python packages: not under test here.
  File('${proj.path}/tool/verify_vectors.sh').writeAsStringSync('exit 0\n');
  return proj;
}

ProcessResult _makeIn(
  Directory proj,
  Directory tmp,
  List<String> args, {
  String dart = 'exit 0',
  String swift = 'exit 0',
  Map<String, String>? env,
}) {
  final bin = Directory('${tmp.path}/bin')..createSync();
  for (final e in {'dart': dart, 'swift': swift}.entries) {
    File('${bin.path}/${e.key}').writeAsStringSync('#!/bin/sh\n${e.value}\n');
    Process.runSync('chmod', ['+x', '${bin.path}/${e.key}']);
  }
  return Process.runSync(
    'make',
    args,
    workingDirectory: proj.path,
    environment: {
      'PATH': '${bin.path}:/usr/bin:/bin',
      'PICARD_LOG_DIR': '${tmp.path}/logs',
      ...?env,
    },
    includeParentEnvironment: false,
  );
}
