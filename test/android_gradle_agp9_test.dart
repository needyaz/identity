/// build.gradle.kts must avoid constructs that are errors under AGP 9 / Kotlin 2.4.
library;

import 'dart:io';

import 'package:test/test.dart';

String _script() =>
    File('native/android/crypto/build.gradle.kts').readAsStringSync();

void main() {
  test('uses top-level kotlin compilerOptions, not kotlinOptions', () {
    final text = _script();
    expect(text.contains('kotlinOptions'), isFalse);
    expect(
        RegExp(r'^kotlin\s*\{\s*compilerOptions\s*\{[^}]*'
                r'jvmTarget\.set\(org\.jetbrains\.kotlin\.gradle\.dsl\.JvmTarget\.JVM_17\)',
                multiLine: true)
            .hasMatch(text),
        isTrue);
  });

  test('configures no source set at all', () {
    expect(_script().contains('sourceSets'), isFalse);
    expect(_script().contains('srcDir'), isFalse);
  });

  test('vectors are copied into the default androidTest assets folder', () {
    final text = _script();
    expect(
        text.contains(
            'into(layout.projectDirectory.dir("src/androidTest/assets"))'),
        isTrue);
    expect(text.contains('generated/androidTestAssets'), isFalse);
    expect(File('.gitignore').readAsStringSync().split('\n'),
        contains('native/android/crypto/src/androidTest/assets/'));
  });

  test('the vector copy task still runs before androidTest asset tasks', () {
    final text = _script();
    expect(text.contains('copyCryptoVectors'), isTrue);
    expect(text.contains('dependsOn(copyCryptoVectors)'), isTrue);
  });
}
