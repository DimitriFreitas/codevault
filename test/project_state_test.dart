import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/models/project.dart';
import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/auth_api.dart';
import 'package:codevault/services/api/favorite_api.dart';
import 'package:codevault/services/api/project_api.dart';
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

Map<String, dynamic> projectJson(
  String id, {
  String ownerId = 'u1',
  String status = 'planning',
}) {
  return {
    'id': id,
    'name': 'Projeto $id',
    'description': 'Descrição $id',
    'languages': ['Dart'],
    'technologies': ['Flutter'],
    'status': status,
    'ownerId': ownerId,
    'ownerName': ownerId == 'u1' ? 'Ana Souza' : 'Outro Usuário',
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

AuthApi fakeAuthApi({String token = 'jwt-token', String userId = 'u1'}) {
  return AuthApi(
    client: ApiClient(
      baseUrl: 'http://auth',
      client: MockClient((request) async {
        if (request.url.path == '/auth/login') {
          return jsonResponse({
            'token': token,
            'user': {
              'id': userId,
              'name': 'Ana Souza',
              'username': 'ana.souza',
            },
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

ProjectApi projectApiWith(MockClient client) {
  return ProjectApi(
    client: ApiClient(baseUrl: 'http://projects', client: client),
  );
}

FavoriteApi emptyFavoriteApi() {
  return FavoriteApi(
    client: ApiClient(
      baseUrl: 'http://favorites',
      client: MockClient((request) async {
        return pageResponse([], total: 0);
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

class EmptyRepository implements ProjectRepository {
  const EmptyRepository();

  @override
  Future<AppData> load() async =>
      const AppData(users: [], projects: [], comments: []);
}

AppState buildState({
  required ProjectApi projectApi,
  AuthApi? authApi,
  TokenStore? tokenStore,
  int projectsPageSize = 2,
}) {
  return AppState(
    repository: const EmptyRepository(),
    projectApi: projectApi,
    favoriteApi: emptyFavoriteApi(),
    authApi: authApi ?? fakeAuthApi(),
    tokenStore: tokenStore ?? InMemoryTokenStore(),
    projectsPageSize: projectsPageSize,
  );
}

void main() {
  group('AppState catalog pagination', () {
    test('carrega a primeira página paginada', () async {
      final pages = <String?>[];
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            pages.add(request.url.queryParameters['page']);
            return pageResponse(
              [projectJson('p1'), projectJson('p2')],
              page: 1,
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      await state.load();

      expect(state.status, AppStatus.ready);
      expect(state.projects.map((p) => p.id), ['p1', 'p2']);
      expect(state.hasMoreProjects, isTrue);
      expect(state.projectsLoadMoreError, isNull);
      expect(pages, ['1']);
    });

    test('carrega a próxima página sem duplicar registros', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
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
              page: 1,
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      await state.load();
      await state.loadMoreProjects();

      expect(state.projects.map((p) => p.id), ['p1', 'p2', 'p3']);
      expect(state.hasMoreProjects, isFalse);
    });

    test('não dispara requisições simultâneas de próxima página', () async {
      final completer = Completer<http.Response>();
      final pages = <String?>[];
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            pages.add(page);
            if (page == '2') {
              return completer.future;
            }
            return pageResponse(
              [projectJson('p1'), projectJson('p2')],
              page: 1,
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      await state.load();
      final first = state.loadMoreProjects();
      final second = state.loadMoreProjects();
      await second;
      await Future<void>.delayed(Duration.zero);

      expect(pages.where((page) => page == '2').length, 1);
      expect(state.isLoadingMoreProjects, isTrue);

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

      expect(state.projects.map((p) => p.id), ['p1', 'p2', 'p3']);
      expect(state.isLoadingMoreProjects, isFalse);
    });

    test('erro HTTP no carregamento inicial vira estado de erro', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            return jsonResponse({
              'error': 'Erro ao consultar o banco de dados.',
            }, status: 503);
          }),
        ),
      );

      await state.load();

      expect(state.status, AppStatus.error);
      expect(
        state.errorMessage,
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
    });

    test('falha na próxima página pode ser tentada novamente', () async {
      var page2Attempts = 0;
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            if (page == '2') {
              page2Attempts++;
              if (page2Attempts == 1) {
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
              page: 1,
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      await state.load();
      await state.loadMoreProjects();

      expect(state.projects.length, 2);
      expect(state.hasMoreProjects, isTrue);
      expect(state.projectsLoadMoreError, isNotNull);

      await state.loadMoreProjects();

      expect(state.projects.map((p) => p.id), ['p1', 'p2', 'p3']);
      expect(state.projectsLoadMoreError, isNull);
      expect(page2Attempts, 2);
    });
  });

  group('AppState my projects', () {
    test('consulta o endpoint autenticado com o token da sessão', () async {
      final headers = <String?>[];
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            if (request.url.path == '/users/u1/projects') {
              headers.add(headerOf(request, 'authorization'));
              return pageResponse([projectJson('p9')], total: 1);
            }
            return pageResponse([]);
          }),
        ),
      );

      expect(await state.login('ana.souza', 'test-password-ana'), isTrue);
      await state.loadMyProjects();

      expect(headers.single, 'Bearer jwt-token');
      expect(state.myProjects.map((p) => p.id), ['p9']);
      expect(state.myProjectsError, isNull);
    });

    test('erro ao carregar meus projetos expõe mensagem', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            return jsonResponse({
              'error': 'Erro ao consultar o banco de dados.',
            }, status: 503);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');
      await state.loadMyProjects();

      expect(
        state.myProjectsError,
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
      expect(state.myProjects, isEmpty);
    });

    test('logout limpa os projetos do usuário', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            return pageResponse([projectJson('p9')], total: 1);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');
      await state.loadMyProjects();
      expect(state.myProjects, isNotEmpty);

      await state.logout();

      expect(state.myProjects, isEmpty);
      expect(state.authToken, isNull);
    });
  });

  group('AppState create project', () {
    test('envia JWT, omite ownerId e usa o id do backend', () async {
      late http.Request captured;
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            if (request.method == 'POST' && request.url.path == '/projects') {
              captured = request;
              return jsonResponse(projectJson('server-1'), status: 201);
            }
            return pageResponse([]);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');
      final project = await state.addProject(
        name: 'Novo App',
        description: 'Descrição',
        languages: const ['Dart'],
        technologies: const ['Flutter'],
        status: ProjectStatus.inDevelopment,
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(body.containsKey('ownerId'), isFalse);
      expect(body['status'], 'inDevelopment');
      expect(project.id, 'server-1');
      expect(state.projects.any((p) => p.id == 'server-1'), isTrue);
      expect(state.myProjects.any((p) => p.id == 'server-1'), isTrue);
    });

    test('erro do backend é propagado sem adicionar o projeto', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            if (request.method == 'POST' && request.url.path == '/projects') {
              return jsonResponse({
                'error': 'Campo "name" é obrigatório.',
              }, status: 400);
            }
            return pageResponse([]);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');

      await expectLater(
        state.addProject(
          name: '',
          description: 'Descrição',
          languages: const ['Dart'],
          technologies: const ['Flutter'],
          status: ProjectStatus.planning,
        ),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400),
        ),
      );

      expect(state.projects, isEmpty);
      expect(state.myProjects, isEmpty);
    });

    test('criação exige sessão autenticada', () async {
      final state = buildState(
        projectApi: projectApiWith(
          MockClient((request) async {
            return pageResponse([]);
          }),
        ),
      );

      await expectLater(
        state.addProject(
          name: 'Novo',
          description: 'Descrição',
          languages: const ['Dart'],
          technologies: const ['Flutter'],
          status: ProjectStatus.planning,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
