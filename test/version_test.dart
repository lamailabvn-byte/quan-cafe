import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/config.dart';

/// appVersion/appBuild trong config.dart phải khớp pubspec.yaml, nếu không app tự cập nhật sai.
void main() {
  test('phiên bản trong config khớp pubspec', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.trim(), 'version: $appVersion+$appBuild');
  });
}
