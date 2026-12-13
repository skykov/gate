import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:usque/core/windows_paths.dart';

void main() {
  test('prefers the environment value when the shell provided one', () {
    expect(
      resolveWindowsLocalAppData(
        local: r'C:\Users\gate\AppData\Local',
        profile: r'C:\Users\gate',
      ),
      r'C:\Users\gate\AppData\Local',
    );
  });

  test('falls back to USERPROFILE when LOCALAPPDATA is missing', () {
    expect(
      resolveWindowsLocalAppData(profile: r'C:\Users\gate'),
      'C:${Platform.pathSeparator}Users${Platform.pathSeparator}gate'
      '${Platform.pathSeparator}AppData${Platform.pathSeparator}Local',
    );
  });

  test('reports nothing when neither variable is present', () {
    expect(resolveWindowsLocalAppData(), isNull);
    expect(resolveWindowsLocalAppData(local: '', profile: ''), isNull);
  });
}
