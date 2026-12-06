import 'package:flutter/foundation.dart';

/// Centralized HTTP configuration for the CodeVault backend services.
///
/// All hosts and ports live here so the rest of the application never needs
/// to hard-code an address. The host can be overridden at build time, e.g.:
///
/// ```
/// flutter run --dart-define=API_HOST=192.168.0.10
/// ```
class AppConfig {
  AppConfig._();

  static const String _hostOverride = String.fromEnvironment('API_HOST');

  static const int authPort = int.fromEnvironment(
    'AUTH_PORT',
    defaultValue: 5001,
  );
  static const int projectPort = int.fromEnvironment(
    'PROJECT_PORT',
    defaultValue: 5002,
  );
  static const int commentPort = int.fromEnvironment(
    'COMMENT_PORT',
    defaultValue: 5003,
  );
  static const int favoritePort = int.fromEnvironment(
    'FAVORITE_PORT',
    defaultValue: 5005,
  );

  /// Host used to reach the backend services.
  ///
  /// - Web and Linux/desktop: `localhost`.
  /// - Android emulator: `10.0.2.2` (the host loopback from the emulator).
  /// - `API_HOST` dart-define always wins when provided.
  static String get host {
    if (_hostOverride.isNotEmpty) {
      return _hostOverride;
    }
    if (kIsWeb) {
      return 'localhost';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return '10.0.2.2';
    }
    return 'localhost';
  }

  static String _baseUrl(int port) => 'http://$host:$port';

  static String get authBaseUrl => _baseUrl(authPort);
  static String get projectBaseUrl => _baseUrl(projectPort);
  static String get commentBaseUrl => _baseUrl(commentPort);
  static String get favoriteBaseUrl => _baseUrl(favoritePort);
}
