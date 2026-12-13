/// The contract of tool/android_device.sh: ids from PICARD_DEVICE_IDS, FAIL: lines, no Mac paths.
library;

import 'dart:io';

import 'package:test/test.dart';

Directory _tmp() {
  final d = Directory.systemTemp.createTempSync('adbtest');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

File _fakeAdb(Directory dir, String body) {
  final f = File('${dir.path}/adb')..writeAsStringSync('#!/bin/sh\n$body\n');
  Process.runSync('chmod', ['+x', f.path]);
  return f;
}

void main() {
  test('script has no Mac path written in', () {
    final text = File('tool/android_device.sh').readAsStringSync();
    expect(text.contains('/Users/'), isFalse);
    expect(text.contains('Library/Android'), isFalse);
    expect(text.contains(r'$HOME'), isFalse);
  });

  test('prints FAIL: when PICARD_DEVICE_IDS is unset', () {
    final r = Process.runSync('bash', ['tool/android_device.sh'],
        environment: {'PICARD_LOG_DIR': Directory.systemTemp.path},
        includeParentEnvironment: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), startsWith('FAIL:'));
  });

  test('FAIL: line when the device never boots, within the deadline', () {
    final tmp = _tmp();
    final fake = _fakeAdb(tmp, 'exit 1');
    final r = Process.runSync('bash', ['tool/android_device.sh'],
        environment: {
          'PICARD_DEVICE_IDS': 'emu-1',
          'PICARD_LOG_DIR': tmp.path,
          'ADB': fake.path,
          'BOOT_DEADLINE': '1',
          'PATH': '/usr/bin:/bin',
        },
        includeParentEnvironment: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL:'));
  });

  test('prints exactly the given serials when booted', () {
    final tmp = _tmp();
    final fake = _fakeAdb(
        tmp, 'case "\$3" in get-state) echo device;; shell) echo 1;; esac');
    final r = Process.runSync('bash', ['tool/android_device.sh'],
        environment: {
          'PICARD_DEVICE_IDS': 'emu-1 emu-2',
          'PICARD_LOG_DIR': tmp.path,
          'ADB': fake.path,
          'PATH': '/usr/bin:/bin',
        },
        includeParentEnvironment: false);
    expect(r.exitCode, 0);
    expect(r.stdout.toString().trim().split('\n'), ['emu-1', 'emu-2']);
  });

  test('prints FAIL: when PICARD_LOG_DIR is unset', () {
    final r = Process.runSync('bash', ['tool/android_device.sh'],
        environment: {'PICARD_DEVICE_IDS': 'emu-1'},
        includeParentEnvironment: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), startsWith('FAIL:'));
  });

  test('prints FAIL: when adb is not found', () {
    final tmp = _tmp();
    final r = Process.runSync('bash', ['tool/android_device.sh'],
        environment: {
          'PICARD_DEVICE_IDS': 'emu-1',
          'PICARD_LOG_DIR': tmp.path,
          'ADB': '${tmp.path}/no-such-adb',
          'PATH': '/usr/bin:/bin',
        },
        includeParentEnvironment: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), startsWith('FAIL:'));
  });

  test('make test-android prints FAIL: when PICARD_LOG_DIR is unset', () {
    final r = Process.runSync('make', ['test-android'],
        environment: {'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin'},
        includeParentEnvironment: false);
    expect(r.exitCode, isNot(0));
    expect(r.stdout.toString(), contains('FAIL: PICARD_LOG_DIR'));
  });
}
