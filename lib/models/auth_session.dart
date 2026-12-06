import 'app_user.dart';
import 'model_parsing.dart';

/// Authenticated session returned by the auth-service.
///
/// Mirrors the backend payload:
/// `{"token": "...", "user": {"id": "...", "name": "...", "username": "..."}}`.
class AuthSession {
  const AuthSession({required this.token, required this.user});

  /// JWT issued by the backend.
  final String token;

  /// Authenticated user. Never carries a password.
  final AppUser user;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final token = requireString(json, 'token');

    final rawUser = json['user'];
    if (rawUser is! Map) {
      throw const DataParseException('Campo "user" ausente ou inválido.');
    }

    return AuthSession(
      token: token,
      user: AppUser.fromJson(Map<String, dynamic>.from(rawUser)),
    );
  }
}
