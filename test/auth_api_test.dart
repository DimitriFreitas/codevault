import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/auth_api.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

AuthApi buildApi(MockClient client) {
  return AuthApi(
    client: ApiClient(baseUrl: 'http://localhost:5001', client: client),
  );
}

const _userJson = {'id': 'u1', 'name': 'Ana Souza', 'username': 'ana.souza'};

void main() {
  group('AuthApi.login', () {
    test('envia credenciais e converte a resposta em AuthSession', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse({'token': 'jwt-token', 'user': _userJson});
        }),
      );

      final session = await api.login('ana.souza', 'test-password-ana');

      expect(captured.method, 'POST');
      expect(captured.url.path, '/auth/login');
      expect(jsonDecode(captured.body), {
        'username': 'ana.souza',
        'password': 'test-password-ana',
      });
      expect(session.token, 'jwt-token');
      expect(session.user.id, 'u1');
    });

    test('propaga 401 como ApiException sem expor a senha', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Usuário ou senha inválidos.',
          }, status: 401);
        }),
      );

      try {
        await api.login('ana.souza', 'senha-secreta');
        fail('deveria lançar ApiException');
      } on ApiException catch (error) {
        expect(error.statusCode, 401);
        expect(error.message, 'Usuário ou senha inválidos.');
        expect(error.toString(), isNot(contains('senha-secreta')));
      }
    });

    test('converte resposta sem user em invalidResponse', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'token': 'jwt-token'});
        }),
      );

      await expectLater(
        api.login('ana.souza', 'test-password-ana'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.invalidResponse,
          ),
        ),
      );
    });

    test('converte resposta que não é objeto em invalidResponse', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse(['não é um objeto']);
        }),
      );

      await expectLater(
        api.login('ana.souza', 'test-password-ana'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.invalidResponse,
          ),
        ),
      );
    });
  });

  group('AuthApi.logout', () {
    test('envia POST /auth/logout com bearer token', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse({'message': 'ok'});
        }),
      );

      await api.logout('jwt-token');

      expect(captured.method, 'POST');
      expect(captured.url.path, '/auth/logout');
      expect(captured.headers['authorization'], 'Bearer jwt-token');
    });
  });
}
