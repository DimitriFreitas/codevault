import '../../config/app_config.dart';
import '../../models/auth_session.dart';
import '../../models/model_parsing.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Authentication operations against the auth-service.
class AuthApi {
  AuthApi({ApiClient? client})
    : _client = client ?? ApiClient(baseUrl: AppConfig.authBaseUrl);

  final ApiClient _client;

  /// Authenticates [username]/[password] and returns the issued session.
  ///
  /// The password is only sent in the request body; it is never included in
  /// logs or error messages.
  Future<AuthSession> login(String username, String password) async {
    final response = await _client.post(
      '/auth/login',
      body: {'username': username, 'password': password},
    );

    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse('Resposta de autenticação inválida.');
    }

    try {
      return AuthSession.fromJson(json);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de autenticação inválida.',
        cause: error,
      );
    }
  }

  /// Invalidates the session identified by [token] on the backend.
  Future<void> logout(String token) async {
    await _client.post('/auth/logout', token: token);
  }

  Map<String, dynamic>? _asJsonMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return null;
  }
}
