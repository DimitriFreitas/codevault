import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/auth_api.dart';
import 'package:codevault/services/api/favorite_api.dart';
import 'package:codevault/services/project_repository.dart';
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

Map<String, dynamic> projectJson(String id, {String ownerId = 'u1'}) {
  return {
    'id': id,
    'name': 'Projeto $id',
    'description': 'Descrição $id',
    'languages': ['Dart'],
    'technologies': ['Flutter'],
    'status': 'planning',
    'ownerId': ownerId,
    'ownerName': ownerId == 'u1' ? 'Ana Souza' : 'Bruno Lima',
  };
}

http.Response pageResponse(
  List<Map<String, dynamic>> items, {
  int page = 1,
  int limit = 10,
  int? total,
  bool? hasMore,
}) {
  return jsonResponse({
    'items': items,
    'page': page,
    'limit': limit,
    'total': total ?? items.length,
    'hasMore': hasMore ?? false,
  });
}

AuthApi fakeAuthApi({
  String token = 'jwt-token',
  String userId = 'u1',
  String name = 'Ana Souza',
}) {
  return AuthApi(
    client: ApiClient(
      baseUrl: 'http://auth',
      client: MockClient((request) async {
        if (request.url.path == '/auth/login') {
          return jsonResponse({
            'token': token,
            'user': {'id': userId, 'name': name, 'username': 'ana.souza'},
          });
        }
        if (request.url.path == '/auth/logout') {
          return jsonResponse({'message': 'ok'});
        }
        return jsonResponse({'error': 'not found'}, status: 404);
      }),
    ),
  );
}

AuthApi switchableAuthApi() {
  return AuthApi(
    client: ApiClient(
      baseUrl: 'http://auth',
      client: MockClient((request) async {
        if (request.url.path == '/auth/login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final username = body['username'] as String?;
          final password = body['password'] as String?;
          const users = {
            'ana.souza': ('u1', 'Ana Souza', 'test-password-ana'),
            'bruno.lima': ('u2', 'Bruno Lima', 'test-password-bruno'),
          };
          final entry = username == null ? null : users[username];
          if (entry == null || entry.$3 != password) {
            return jsonResponse({
              'error': 'Usuário ou senha inválidos.',
            }, status: 401);
          }
          return jsonResponse({
            'token': 'jwt-${entry.$1}',
            'user': {'id': entry.$1, 'name': entry.$2, 'username': username},
          });
        }
        if (request.url.path == '/auth/logout') {
          return jsonResponse({'message': 'ok'});
        }
        return jsonResponse({'error': 'not found'}, status: 404);
      }),
    ),
  );
}

FavoriteApi favoriteApiWith(MockClient client) {
  return FavoriteApi(
    client: ApiClient(baseUrl: 'http://favorites', client: client),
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

class EmptyRepository implements ProjectRepository {
  const EmptyRepository();

  @override
  Future<AppData> load() async =>
      const AppData(users: [], projects: [], comments: []);
}

AppState buildState({
  required FavoriteApi favoriteApi,
  AuthApi? authApi,
  TokenStore? tokenStore,
  int favoritesPageSize = 2,
}) {
  return AppState(
    repository: const EmptyRepository(),
    favoriteApi: favoriteApi,
    authApi: authApi ?? fakeAuthApi(),
    tokenStore: tokenStore ?? InMemoryTokenStore(),
    favoritesPageSize: favoritesPageSize,
  );
}

/// Lets the login-triggered favorites request settle.
Future<void> waitForFavorites(AppState state) async {
  for (var i = 0; i < 100 && state.isLoadingFavorites; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('AppState favorites loading', () {
    test(
      'usa o id do usuário autenticado, o JWT e pagina a listagem',
      () async {
        late http.Request captured;
        final state = buildState(
          favoriteApi: favoriteApiWith(
            MockClient((request) async {
              captured = request;
              return pageResponse(
                [projectJson('p1'), projectJson('p2')],
                limit: 2,
                total: 3,
                hasMore: true,
              );
            }),
          ),
        );

        expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
        await waitForFavorites(state);

        expect(captured.method, 'GET');
        expect(captured.url.path, '/users/u1/favorites');
        expect(captured.url.queryParameters, {'page': '1', 'limit': '2'});
        expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
        expect(state.favoriteProjects.map((p) => p.id), ['p1', 'p2']);
        expect(state.isFavorite('p1'), isTrue);
        expect(state.isFavorite('p2'), isTrue);
        expect(state.hasMoreFavorites, isTrue);
        expect(state.favoritesError, isNull);
      },
    );

    test('não depende dos projetos do catálogo', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            return pageResponse([projectJson('p9')], total: 1);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      expect(state.projects, isEmpty);
      expect(state.favoriteProjects.map((p) => p.id), ['p9']);
      expect(state.projectById('p9')?.name, 'Projeto p9');
    });

    test('lista vazia não é erro', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            return pageResponse([], total: 0, hasMore: false);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      expect(state.favoriteProjects, isEmpty);
      expect(state.favoritesError, isNull);
      expect(state.hasMoreFavorites, isFalse);
    });

    test('login não é bloqueado pela listagem de favoritos', () async {
      final completer = Completer<http.Response>();
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async => completer.future),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      expect(state.isAuthenticated, isTrue);
      expect(state.isLoadingFavorites, isTrue);
      expect(state.favoritesError, isNull);

      completer.complete(pageResponse([], total: 0));
      await waitForFavorites(state);
      expect(state.isLoadingFavorites, isFalse);
    });

    test('falha nos favoritos não invalida a sessão', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            return jsonResponse({
              'error': 'Erro ao consultar o banco de dados.',
            }, status: 503);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      expect(state.isAuthenticated, isTrue);
      expect(state.currentUser?.id, 'u1');
      expect(
        state.favoritesError,
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
      expect(state.favoriteProjects, isEmpty);
    });

    test('erro inicial permite nova tentativa', () async {
      var calls = 0;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            calls++;
            if (calls == 1) {
              return jsonResponse({
                'error': 'Erro ao consultar o banco de dados.',
              }, status: 503);
            }
            return pageResponse([projectJson('p1')], total: 1);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);
      expect(state.favoritesError, isNotNull);

      await state.loadFavorites();

      expect(state.favoritesError, isNull);
      expect(state.favoriteProjects.map((p) => p.id), ['p1']);
    });
  });

  group('AppState favorites pagination', () {
    test('carrega a próxima página sem duplicar', () async {
      final pages = <String?>[];
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            pages.add(page);
            if (page == '2') {
              return pageResponse(
                [projectJson('p2'), projectJson('p3')],
                page: 2,
                limit: 2,
                total: 3,
                hasMore: false,
              );
            }
            return pageResponse(
              [projectJson('p1'), projectJson('p2')],
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);
      await state.loadMoreFavorites();

      expect(pages, ['1', '2']);
      expect(state.favoriteProjects.map((p) => p.id), ['p1', 'p2', 'p3']);
      expect(state.hasMoreFavorites, isFalse);
    });

    test('não dispara requisições simultâneas de próxima página', () async {
      final completer = Completer<http.Response>();
      var page2Calls = 0;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            if (page == '2') {
              page2Calls++;
              return completer.future;
            }
            return pageResponse(
              [projectJson('p1'), projectJson('p2')],
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      final first = state.loadMoreFavorites();
      final second = state.loadMoreFavorites();
      await Future<void>.delayed(Duration.zero);
      expect(page2Calls, 1);

      completer.complete(
        pageResponse(
          [projectJson('p3')],
          page: 2,
          limit: 2,
          total: 3,
          hasMore: false,
        ),
      );
      await first;
      await second;

      expect(page2Calls, 1);
      expect(state.favoriteProjects.map((p) => p.id), ['p1', 'p2', 'p3']);
    });

    test('erro na próxima página pode ser tentado novamente', () async {
      var page2Calls = 0;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            if (page == '2') {
              page2Calls++;
              if (page2Calls == 1) {
                return jsonResponse({
                  'error': 'Erro ao consultar o banco de dados.',
                }, status: 503);
              }
              return pageResponse(
                [projectJson('p3')],
                page: 2,
                limit: 2,
                total: 3,
                hasMore: false,
              );
            }
            return pageResponse(
              [projectJson('p1'), projectJson('p2')],
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.loadMoreFavorites();
      expect(
        state.favoritesLoadMoreError,
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
      expect(state.favoriteProjects.map((p) => p.id), ['p1', 'p2']);

      await state.loadMoreFavorites();
      expect(state.favoritesLoadMoreError, isNull);
      expect(state.favoriteProjects.map((p) => p.id), ['p1', 'p2', 'p3']);
    });
  });

  group('AppState favorite toggling', () {
    test('adiciona favorito via POST e atualiza o coração', () async {
      late http.Request captured;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              captured = request;
              return jsonResponse({
                'projectId': 'p7',
                'favorited': true,
              }, status: 201);
            }
            return pageResponse([]);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.toggleFavorite('p7');

      expect(captured.method, 'POST');
      expect(captured.url.path, '/projects/p7/favorites');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(state.isFavorite('p7'), isTrue);
      expect(state.favoriteActionError, isNull);
    });

    test('adição idempotente mantém o favorito', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              return jsonResponse({
                'projectId': 'p7',
                'favorited': true,
                'alreadyFavorited': true,
              });
            }
            return pageResponse([]);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.toggleFavorite('p7');

      expect(state.isFavorite('p7'), isTrue);
      expect(state.favoriteActionError, isNull);
    });

    test('remove favorito via DELETE e atualiza lista e coração', () async {
      late http.Request captured;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'DELETE') {
              captured = request;
              return jsonResponse(null, status: 204);
            }
            return pageResponse([projectJson('p1')], total: 1);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);
      expect(state.isFavorite('p1'), isTrue);

      await state.toggleFavorite('p1');

      expect(captured.method, 'DELETE');
      expect(captured.url.path, '/projects/p1/favorites');
      expect(state.isFavorite('p1'), isFalse);
      expect(state.favoriteProjects, isEmpty);
      expect(state.favoriteActionError, isNull);
    });

    test('DELETE 404 é tratado como estado já alcançado', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'DELETE') {
              return jsonResponse({
                'error': 'Favorito não encontrado.',
              }, status: 404);
            }
            return pageResponse([projectJson('p1')], total: 1);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.toggleFavorite('p1');

      expect(state.isFavorite('p1'), isFalse);
      expect(state.favoriteProjects, isEmpty);
      expect(state.favoriteActionError, isNull);
    });

    test('bloqueia operações simultâneas para o mesmo projeto', () async {
      final completer = Completer<http.Response>();
      var postCalls = 0;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              postCalls++;
              return completer.future;
            }
            return pageResponse([]);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      final first = state.toggleFavorite('p7');
      final second = state.toggleFavorite('p7');
      await Future<void>.delayed(Duration.zero);

      expect(postCalls, 1);
      expect(state.isTogglingFavorite('p7'), isTrue);

      completer.complete(
        jsonResponse({'projectId': 'p7', 'favorited': true}, status: 201),
      );
      await first;
      await second;

      expect(postCalls, 1);
      expect(state.isFavorite('p7'), isTrue);
      expect(state.isTogglingFavorite('p7'), isFalse);
    });

    test('falha ao adicionar não altera o estado local', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              return jsonResponse({
                'error': 'Erro ao salvar o favorito.',
              }, status: 503);
            }
            return pageResponse([]);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.toggleFavorite('p7');

      expect(state.isFavorite('p7'), isFalse);
      expect(state.favoriteProjects, isEmpty);
      expect(
        state.favoriteActionError,
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
    });

    test('falha ao remover mantém favorito e lista', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.method == 'DELETE') {
              return jsonResponse({
                'error': 'Erro ao remover o favorito.',
              }, status: 503);
            }
            return pageResponse([projectJson('p1')], total: 1);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);

      await state.toggleFavorite('p1');

      expect(state.isFavorite('p1'), isTrue);
      expect(state.favoriteProjects.map((p) => p.id), ['p1']);
      expect(state.favoriteActionError, isNotNull);
    });

    test('sem autenticação não envia requisição', () async {
      var calls = 0;
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            calls++;
            return pageResponse([]);
          }),
        ),
      );

      await state.toggleFavorite('p1');

      expect(calls, 0);
      expect(state.isFavorite('p1'), isFalse);
    });
  });

  group('AppState favorites session isolation', () {
    test('logout limpa ids, listagem e flags', () async {
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            return pageResponse([projectJson('p1')], total: 2, hasMore: true);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);
      expect(state.isFavorite('p1'), isTrue);

      await state.logout();

      expect(state.favoriteProjects, isEmpty);
      expect(state.isFavorite('p1'), isFalse);
      expect(state.hasMoreFavorites, isFalse);
      expect(state.isLoadingFavorites, isFalse);
      expect(state.favoritesError, isNull);
      expect(state.favoriteActionError, isNull);
      expect(state.authToken, isNull);
    });

    test('troca de usuário não mistura favoritos', () async {
      final paths = <String>[];
      final tokens = <String?>[];
      final state = AppState(
        repository: const EmptyRepository(),
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            paths.add(request.url.path);
            tokens.add(headerOf(request, 'authorization'));
            if (request.url.path.startsWith('/users/u1/')) {
              return pageResponse([projectJson('p1')], total: 1);
            }
            if (request.url.path.startsWith('/users/u2/')) {
              return pageResponse([projectJson('p2', ownerId: 'u2')], total: 1);
            }
            return pageResponse([]);
          }),
        ),
        authApi: switchableAuthApi(),
        tokenStore: InMemoryTokenStore(),
        favoritesPageSize: 2,
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await waitForFavorites(state);
      expect(state.isFavorite('p1'), isTrue);

      await state.logout();
      expect(state.isFavorite('p1'), isFalse);

      expect(await state.login('bruno.lima', 'test-password-bruno'), isTrue);
      await waitForFavorites(state);

      expect(state.favoriteProjects.map((p) => p.id), ['p2']);
      expect(state.isFavorite('p1'), isFalse);
      expect(state.isFavorite('p2'), isTrue);
      expect(paths, ['/users/u1/favorites', '/users/u2/favorites']);
      expect(tokens, ['Bearer jwt-u1', 'Bearer jwt-u2']);
    });

    test('resposta atrasada após logout é descartada', () async {
      final completer = Completer<http.Response>();
      final state = buildState(
        favoriteApi: favoriteApiWith(
          MockClient((request) async => completer.future),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      expect(state.isLoadingFavorites, isTrue);

      await state.logout();
      completer.complete(pageResponse([projectJson('p1')], total: 1));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(state.favoriteProjects, isEmpty);
      expect(state.isFavorite('p1'), isFalse);
      expect(state.isLoadingFavorites, isFalse);
      expect(state.favoritesError, isNull);
      expect(state.currentUser, isNull);
    });

    test('resposta atrasada de outro usuário é descartada', () async {
      final firstCompleter = Completer<http.Response>();
      final state = AppState(
        repository: const EmptyRepository(),
        favoriteApi: favoriteApiWith(
          MockClient((request) async {
            if (request.url.path.startsWith('/users/u1/')) {
              return firstCompleter.future;
            }
            if (request.url.path.startsWith('/users/u2/')) {
              return pageResponse([projectJson('p2', ownerId: 'u2')], total: 1);
            }
            return pageResponse([]);
          }),
        ),
        authApi: switchableAuthApi(),
        tokenStore: InMemoryTokenStore(),
        favoritesPageSize: 2,
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await state.logout();

      expect(await state.login('bruno.lima', 'test-password-bruno'), isTrue);
      await waitForFavorites(state);

      firstCompleter.complete(pageResponse([projectJson('p1')], total: 1));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(state.favoriteProjects.map((p) => p.id), ['p2']);
      expect(state.isFavorite('p1'), isFalse);
      expect(state.isFavorite('p2'), isTrue);
    });
  });
}
