import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/auth_api.dart';
import 'package:codevault/services/api/favorite_api.dart';
import 'package:codevault/services/token_store.dart';
import 'package:codevault/state/app_state.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

AuthApi authApiWith(MockClient client) {
  return AuthApi(
    client: ApiClient(baseUrl: 'http://localhost:5001', client: client),
  );
}

/// Favorites are loaded in the background after login; keep auth tests offline.
FavoriteApi emptyFavoriteApi() {
  return FavoriteApi(
    client: ApiClient(
      baseUrl: 'http://favorites',
      client: MockClient((request) async {
        return jsonResponse({
          'items': [],
          'page': 1,
          'limit': 10,
          'total': 0,
          'hasMore': false,
        });
      }),
    ),
  );
}

String? headerOf(http.Request request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value;
    }
  }
  return null;
}

const _userJson = {'id': 'u1', 'name': 'Ana Souza', 'username': 'ana.souza'};
const _successBody = {'token': 'jwt-token', 'user': _userJson};

void main() {
  group('AppState login', () {
    test('login bem-sucedido atualiza usuário e salva o token', () async {
      final store = InMemoryTokenStore();
      final state = AppState(
        authApi: authApiWith(
          MockClient((request) async {
            return jsonResponse(_successBody);
          }),
        ),
        favoriteApi: emptyFavoriteApi(),
        tokenStore: store,
      );

      final success = await state.login('ana.souza', 'test-password-ana');

      expect(success, isTrue);
      expect(state.isAuthenticated, isTrue);
      expect(state.currentUser?.id, 'u1');
      expect(state.currentUser?.displayName, 'Ana Souza');
      expect(state.authError, isNull);
      expect(state.authToken, 'jwt-token');
      expect(store.token, 'jwt-token');
      expect(state.isAuthenticating, isFalse);
    });

    test(
      'credenciais inválidas (401) não autenticam e expõem mensagem',
      () async {
        final store = InMemoryTokenStore();
        final state = AppState(
          authApi: authApiWith(
            MockClient((request) async {
              return jsonResponse({
                'error': 'Usuário ou senha inválidos.',
              }, status: 401);
            }),
          ),
          favoriteApi: emptyFavoriteApi(),
          tokenStore: store,
        );

        final success = await state.login('ana.souza', 'errada');

        expect(success, isFalse);
        expect(state.isAuthenticated, isFalse);
        expect(state.currentUser, isNull);
        expect(state.authToken, isNull);
        expect(store.token, isNull);
        expect(state.authError, 'Usuário ou senha inválidos.');
        expect(state.isAuthenticating, isFalse);
      },
    );

    test(
      'falha de conexão mantém usuário nulo e mensagem compreensível',
      () async {
        final state = AppState(
          authApi: authApiWith(
            MockClient((request) async {
              throw http.ClientException('sem rede', request.url);
            }),
          ),
          favoriteApi: emptyFavoriteApi(),
          tokenStore: InMemoryTokenStore(),
        );

        final success = await state.login('ana.souza', 'test-password-ana');

        expect(success, isFalse);
        expect(state.currentUser, isNull);
        expect(state.isAuthenticated, isFalse);
        expect(state.authError, 'Não foi possível conectar ao servidor.');
      },
    );

    test('resposta inválida do servidor não autentica', () async {
      final state = AppState(
        authApi: authApiWith(
          MockClient((request) async {
            return jsonResponse({'token': 'jwt-token'});
          }),
        ),
        favoriteApi: emptyFavoriteApi(),
        tokenStore: InMemoryTokenStore(),
      );

      final success = await state.login('ana.souza', 'test-password-ana');

      expect(success, isFalse);
      expect(state.currentUser, isNull);
      expect(state.authError, 'Resposta inválida do servidor.');
    });

    test(
      'impede login duplicado enquanto a requisição está em andamento',
      () async {
        final completer = Completer<http.Response>();
        var calls = 0;
        final state = AppState(
          authApi: authApiWith(
            MockClient((request) async {
              calls++;
              return completer.future;
            }),
          ),
          favoriteApi: emptyFavoriteApi(),
          tokenStore: InMemoryTokenStore(),
        );

        final first = state.login('ana.souza', 'test-password-ana');
        final second = await state.login('ana.souza', 'test-password-ana');

        expect(second, isFalse);
        expect(state.isAuthenticating, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(calls, 1);

        completer.complete(jsonResponse(_successBody));
        expect(await first, isTrue);
        expect(state.isAuthenticating, isFalse);
      },
    );
  });

  group('AppState logout', () {
    test('remove token e sessão após logout bem-sucedido', () async {
      var logoutCalls = 0;
      String? logoutToken;
      final store = InMemoryTokenStore();
      final state = AppState(
        authApi: authApiWith(
          MockClient((request) async {
            if (request.url.path == '/auth/logout') {
              logoutCalls++;
              logoutToken = headerOf(request, 'authorization');
              return jsonResponse({'message': 'ok'});
            }
            return jsonResponse(_successBody);
          }),
        ),
        favoriteApi: emptyFavoriteApi(),
        tokenStore: store,
      );

      await state.login('ana.souza', 'test-password-ana');
      expect(state.isAuthenticated, isTrue);

      await state.logout();

      expect(logoutCalls, 1);
      expect(logoutToken, 'Bearer jwt-token');
      expect(store.token, isNull);
      expect(state.authToken, isNull);
      expect(state.currentUser, isNull);
      expect(state.isAuthenticated, isFalse);
    });

    test('limpa a sessão mesmo quando a API de logout falha', () async {
      final store = InMemoryTokenStore();
      final state = AppState(
        authApi: authApiWith(
          MockClient((request) async {
            if (request.url.path == '/auth/logout') {
              throw http.ClientException('sem rede', request.url);
            }
            return jsonResponse(_successBody);
          }),
        ),
        favoriteApi: emptyFavoriteApi(),
        tokenStore: store,
      );

      await state.login('ana.souza', 'test-password-ana');

      await state.logout();

      expect(store.token, isNull);
      expect(state.authToken, isNull);
      expect(state.currentUser, isNull);
      expect(state.isAuthenticated, isFalse);
    });

    test('logout durante login em andamento descarta o resultado', () async {
      final completer = Completer<http.Response>();
      final store = InMemoryTokenStore();
      final state = AppState(
        authApi: authApiWith(
          MockClient((request) async {
            return completer.future;
          }),
        ),
        favoriteApi: emptyFavoriteApi(),
        tokenStore: store,
      );

      final loginFuture = state.login('ana.souza', 'test-password-ana');
      await Future<void>.delayed(Duration.zero);

      await state.logout();
      completer.complete(jsonResponse(_successBody));

      expect(await loginFuture, isFalse);
      expect(state.currentUser, isNull);
      expect(state.isAuthenticated, isFalse);
      expect(store.token, isNull);
    });
  });
}
