import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _manifest(String path) => File(path).readAsStringSync();

void main() {
  group('Android manifests', () {
    test('main manifest grants INTERNET to every build type', () {
      final manifest = _manifest('android/app/src/main/AndroidManifest.xml');

      expect(manifest, contains('android:name="android.permission.INTERNET"'));
    });

    test('main manifest does not enable cleartext traffic', () {
      final manifest = _manifest('android/app/src/main/AndroidManifest.xml');

      expect(manifest, isNot(contains('usesCleartextTraffic')));
    });

    test('debug manifest enables cleartext traffic for the local backend', () {
      final manifest = _manifest('android/app/src/debug/AndroidManifest.xml');

      expect(manifest, contains('android:usesCleartextTraffic="true"'));
    });

    test('profile manifest does not enable cleartext traffic', () {
      final manifest = _manifest('android/app/src/profile/AndroidManifest.xml');

      expect(manifest, isNot(contains('usesCleartextTraffic')));
    });
  });
}
