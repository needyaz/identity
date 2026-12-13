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

  test('androidTest assets srcDir gets a File, not a Provider', () {
    final text = _script();
    expect(
        text.contains('layout.buildDirectory.dir("generated/androidTestAssets")'
            '.get().asFile)'),
        isTrue);
    expect(
        RegExp(r'assets\.srcDir\(\s*layout\.buildDirectory\.dir\("[^"]*"\)\s*\)')
            .hasMatch(text),
        isFalse);
  });

  test('the vector copy task still runs before androidTest asset tasks', () {
    final text = _script();
    expect(text.contains('copyCryptoVectors'), isTrue);
    expect(text.contains('dependsOn(copyCryptoVectors)'), isTrue);
    expect(text.contains('generated/androidTestAssets'), isTrue);
  });
}
