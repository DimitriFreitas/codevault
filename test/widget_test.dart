import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/main.dart';
import 'package:codevault/models/app_user.dart';
import 'package:codevault/models/comment.dart';
import 'package:codevault/models/model_parsing.dart';
import 'package:codevault/models/project.dart';
import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/auth_api.dart';
import 'package:codevault/services/api/comment_api.dart';
import 'package:codevault/services/api/favorite_api.dart';
import 'package:codevault/services/api/project_api.dart';
import 'package:codevault/services/project_repository.dart';

http.Response _jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

/// Fake auth-service that authenticates the seeded demo credentials.
AuthApi fakeAuthApi() {
  return AuthApi(
    client: ApiClient(
      baseUrl: 'http://test',
      client: MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/auth/login') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final username = body['username'] as String?;
          final password = body['password'] as String?;
          const users = {
            'ana.souza': ('u1', 'Ana Souza', 'test-password-ana'),
            'bruno.lima': ('u2', 'Bruno Lima', 'test-password-bruno'),
            'carla.mendes': ('u3', 'Carla Mendes', 'test-password-carla'),
          };
          final entry = username == null ? null : users[username];
          if (entry == null || entry.$3 != password) {
            return _jsonResponse({
              'error': 'Usuário ou senha inválidos.',
            }, status: 401);
          }
          return _jsonResponse({
            'token': 'fake-token-$username',
            'user': {'id': entry.$1, 'name': entry.$2, 'username': username},
          });
        }
        if (request.method == 'POST' && request.url.path == '/auth/logout') {
          return _jsonResponse({'message': 'ok'});
        }
        return _jsonResponse({'error': 'not found'}, status: 404);
      }),
    ),
  );
}

/// In-memory fake of the project-service used by widget tests.
class FakeProjectBackend {
  FakeProjectBackend({List<Map<String, dynamic>>? projects})
    : projects = projects ?? seedProjects();

  static const Map<String, String> _userByToken = {
    'fake-token-ana.souza': 'u1',
    'fake-token-bruno.lima': 'u2',
    'fake-token-carla.mendes': 'u3',
  };

  static const Map<String, String> _nameByUserId = {
    'u1': 'Ana Souza',
    'u2': 'Bruno Lima',
    'u3': 'Carla Mendes',
  };

  final List<Map<String, dynamic>> projects;

  int listCalls = 0;
  int userProjectsCalls = 0;
  int createCalls = 0;
  int detailCalls = 0;
  int _created = 0;

  bool failNextList = false;
  bool failCreate = false;
  bool failUserProjects = false;

  Map<String, dynamic>? lastCreateBody;
  String? lastCreateToken;
  bool lastCreateSentOwnerId = false;

  ProjectApi get api => ProjectApi(
    client: ApiClient(baseUrl: 'http://test', client: MockClient(_handle)),
  );

  static List<Map<String, dynamic>> seedProjects() => [
    {
      'id': 'p1',
      'name': 'Projeto Teste',
      'description': 'Descrição do projeto de teste.',
      'languages': ['Dart'],
      'technologies': ['Flutter'],
      'status': 'inDevelopment',
      'ownerId': 'u1',
      'ownerName': 'Ana Souza',
    },
    {
      'id': 'p2',
      'name': 'Segundo Projeto',
      'description': 'Outra descrição.',
      'languages': ['Python'],
      'technologies': ['Django'],
      'status': 'completed',
      'ownerId': 'u2',
      'ownerName': 'Bruno Lima',
    },
  ];

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;

    if (request.method == 'GET' && path == '/projects') {
      listCalls++;
      if (failNextList) {
        failNextList = false;
        return _jsonResponse({'error': 'Falha ao listar.'}, status: 503);
      }
      return _page(request, projects);
    }

    if (request.method == 'GET' && path.startsWith('/projects/')) {
      detailCalls++;
      final id = Uri.decodeComponent(path.substring('/projects/'.length));
      final match = projects.where((project) => project['id'] == id).toList();
      if (match.isEmpty) {
        return _jsonResponse({'error': 'Projeto não encontrado.'}, status: 404);
      }
      return _jsonResponse(match.first);
    }

    final userMatch = RegExp(r'^/users/([^/]+)/projects$').firstMatch(path);
    if (request.method == 'GET' && userMatch != null) {
      userProjectsCalls++;
      if (failUserProjects) {
        return _jsonResponse({'error': 'Falha ao listar.'}, status: 503);
      }
      final token = _tokenOf(request);
      if (token == null || !_userByToken.containsKey(token)) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final userId = Uri.decodeComponent(userMatch.group(1)!);
      final owned = projects
          .where((project) => project['ownerId'] == userId)
          .toList(growable: false);
      return _page(request, owned);
    }

    if (request.method == 'POST' && path == '/projects') {
      createCalls++;
      final token = _tokenOf(request);
      lastCreateToken = token;
      if (token == null) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final ownerId = _userByToken[token];
      if (ownerId == null) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      if (failCreate) {
        return _jsonResponse({
          'error': 'Não foi possível salvar o projeto.',
        }, status: 503);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      lastCreateBody = body;
      lastCreateSentOwnerId = body.containsKey('ownerId');
      final project = {
        'id': 'pnew${++_created}',
        'name': body['name'],
        'description': body['description'],
        'languages': body['languages'],
        'technologies': body['technologies'],
        'status': body['status'],
        'ownerId': ownerId,
        'ownerName': _nameByUserId[ownerId] ?? 'Usuário',
      };
      projects.add(project);
      return _jsonResponse(project, status: 201);
    }

    return _jsonResponse({'error': 'not found'}, status: 404);
  }

  String? _tokenOf(http.Request request) {
    for (final entry in request.headers.entries) {
      if (entry.key.toLowerCase() == 'authorization') {
        final value = entry.value.trim();
        if (value.toLowerCase().startsWith('bearer ')) {
          return value.substring(7).trim();
        }
        return value;
      }
    }
    return null;
  }

  http.Response _page(http.Request request, List<Map<String, dynamic>> source) {
    final page = int.tryParse(request.url.queryParameters['page'] ?? '1') ?? 1;
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '10') ?? 10;
    final total = source.length;
    final start = (page - 1) * limit;
    final items = start >= total
        ? <Map<String, dynamic>>[]
        : source.sublist(start, (start + limit).clamp(0, total));
    return _jsonResponse({
      'items': items,
      'page': page,
      'limit': limit,
      'total': total,
      'hasMore': start + items.length < total,
    });
  }
}

/// In-memory fake of the comment-service used by widget tests.
class FakeCommentBackend {
  FakeCommentBackend({List<Map<String, dynamic>>? comments})
    : comments = comments ?? seedComments();

  static const Map<String, String> _userIdByToken = {
    'fake-token-ana.souza': 'u1',
    'fake-token-bruno.lima': 'u2',
    'fake-token-carla.mendes': 'u3',
  };

  static const Map<String, String> _nameByUserId = {
    'u1': 'Ana Souza',
    'u2': 'Bruno Lima',
    'u3': 'Carla Mendes',
  };

  final List<Map<String, dynamic>> comments;

  int listCalls = 0;
  int createCalls = 0;
  int deleteCalls = 0;
  int _created = 0;

  bool failNextList = false;
  bool failCreate = false;
  Duration listDelay = Duration.zero;

  Map<String, dynamic>? lastCreateBody;
  String? lastCreateToken;

  CommentApi get api => CommentApi(
    client: ApiClient(baseUrl: 'http://test', client: MockClient(_handle)),
  );

  static List<Map<String, dynamic>> seedComments() => [
    {
      'id': 'c1',
      'projectId': 'p1',
      'authorId': 'u2',
      'authorName': 'Bruno Lima',
      'content': 'Comentário inicial.',
      'createdAt': '2026-09-02T14:30:00Z',
    },
  ];

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;

    final projectComments = RegExp(r'^/projects/([^/]+)/comments$')
        .firstMatch(path);
    if (projectComments != null) {
      final projectId = Uri.decodeComponent(projectComments.group(1)!);

      if (request.method == 'GET') {
        listCalls++;
        if (listDelay > Duration.zero) {
          await Future<void>.delayed(listDelay);
        }
        if (failNextList) {
          failNextList = false;
          return _jsonResponse({
            'error': 'Erro ao consultar o banco de dados.',
          }, status: 503);
        }
        final visible = comments
            .where((comment) => comment['projectId'] == projectId)
            .toList(growable: false);
        return _page(request, visible);
      }

      if (request.method == 'POST') {
        createCalls++;
        final token = _tokenOf(request);
        lastCreateToken = token;
        final authorId = token == null ? null : _userIdByToken[token];
        if (authorId == null) {
          return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
        }
        if (failCreate) {
          return _jsonResponse({
            'error': 'Não foi possível salvar o comentário.',
          }, status: 503);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        lastCreateBody = body;
        final content = (body['content'] as String?)?.trim() ?? '';
        if (content.isEmpty) {
          return _jsonResponse({
            'error': 'Campo "content" é obrigatório.',
          }, status: 400);
        }
        final comment = {
          'id': 'cnew${++_created}',
          'projectId': projectId,
          'authorId': authorId,
          'authorName': _nameByUserId[authorId] ?? 'Usuário',
          'content': content,
          'createdAt': '2026-09-05T12:00:00Z',
        };
        comments.add(comment);
        return _jsonResponse(comment, status: 201);
      }
    }

    final commentPath = RegExp(r'^/comments/([^/]+)$').firstMatch(path);
    if (request.method == 'DELETE' && commentPath != null) {
      deleteCalls++;
      final token = _tokenOf(request);
      if (token == null || !_userIdByToken.containsKey(token)) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final id = Uri.decodeComponent(commentPath.group(1)!);
      final before = comments.length;
      comments.removeWhere((comment) => comment['id'] == id);
      if (comments.length == before) {
        return _jsonResponse({
          'error': 'Comentário não encontrado.',
        }, status: 404);
      }
      return _jsonResponse(null, status: 204);
    }

    return _jsonResponse({'error': 'not found'}, status: 404);
  }

  String? _tokenOf(http.Request request) {
    for (final entry in request.headers.entries) {
      if (entry.key.toLowerCase() == 'authorization') {
        final value = entry.value.trim();
        if (value.toLowerCase().startsWith('bearer ')) {
          return value.substring(7).trim();
        }
        return value;
      }
    }
    return null;
  }

  http.Response _page(http.Request request, List<Map<String, dynamic>> source) {
    final page = int.tryParse(request.url.queryParameters['page'] ?? '1') ?? 1;
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '10') ?? 10;
    final total = source.length;
    final start = (page - 1) * limit;
    final items = start >= total
        ? <Map<String, dynamic>>[]
        : source.sublist(start, (start + limit).clamp(0, total));
    return _jsonResponse({
      'items': items,
      'page': page,
      'limit': limit,
      'total': total,
      'hasMore': start + items.length < total,
    });
  }
}

/// In-memory fake of the favorite-service used by widget tests.
class FakeFavoriteBackend {
  FakeFavoriteBackend({
    List<Map<String, dynamic>>? projects,
    Map<String, Set<String>>? favoritesByUser,
  }) : projects = projects ?? FakeProjectBackend.seedProjects(),
       favoritesByUser = favoritesByUser ?? {};

  static const Map<String, String> _userByToken = {
    'fake-token-ana.souza': 'u1',
    'fake-token-bruno.lima': 'u2',
    'fake-token-carla.mendes': 'u3',
  };

  final List<Map<String, dynamic>> projects;
  final Map<String, Set<String>> favoritesByUser;

  int listCalls = 0;
  int addCalls = 0;
  int removeCalls = 0;
  int statusCalls = 0;

  bool failNextList = false;
  bool failAdd = false;
  bool failRemove = false;
  Duration listDelay = Duration.zero;

  FavoriteApi get api => FavoriteApi(
    client: ApiClient(baseUrl: 'http://test', client: MockClient(_handle)),
  );

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;

    final listMatch = RegExp(r'^/users/([^/]+)/favorites$').firstMatch(path);
    if (request.method == 'GET' && listMatch != null) {
      listCalls++;
      final token = _tokenOf(request);
      final authenticatedId = token == null ? null : _userByToken[token];
      if (authenticatedId == null) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final userId = Uri.decodeComponent(listMatch.group(1)!);
      if (userId != authenticatedId) {
        return _jsonResponse({
          'error':
              'Você não tem permissão para acessar favoritos de outro usuário.',
        }, status: 403);
      }
      if (listDelay > Duration.zero) {
        await Future<void>.delayed(listDelay);
      }
      if (failNextList) {
        failNextList = false;
        return _jsonResponse({
          'error': 'Erro ao consultar o banco de dados.',
        }, status: 503);
      }
      final favorites = favoritesByUser[userId] ?? const <String>{};
      final items =
          projects
              .where((project) => favorites.contains(project['id']))
              .toList(growable: false)
            ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
      return _page(request, items);
    }

    final statusMatch = RegExp(r'^/projects/([^/]+)/favorites/status$')
        .firstMatch(path);
    if (request.method == 'GET' && statusMatch != null) {
      statusCalls++;
      final token = _tokenOf(request);
      final userId = token == null ? null : _userByToken[token];
      if (userId == null) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final projectId = Uri.decodeComponent(statusMatch.group(1)!);
      if (!projects.any((project) => project['id'] == projectId)) {
        return _jsonResponse({'error': 'Projeto não encontrado.'}, status: 404);
      }
      final favorited = (favoritesByUser[userId] ?? const <String>{}).contains(
        projectId,
      );
      return _jsonResponse({'projectId': projectId, 'favorited': favorited});
    }

    final favoriteMatch = RegExp(r'^/projects/([^/]+)/favorites$')
        .firstMatch(path);
    if (favoriteMatch != null) {
      final token = _tokenOf(request);
      final userId = token == null ? null : _userByToken[token];
      if (userId == null) {
        return _jsonResponse({'error': 'Não autorizado.'}, status: 401);
      }
      final projectId = Uri.decodeComponent(favoriteMatch.group(1)!);
      if (!projects.any((project) => project['id'] == projectId)) {
        return _jsonResponse({'error': 'Projeto não encontrado.'}, status: 404);
      }
      final favorites = favoritesByUser.putIfAbsent(userId, () => <String>{});

      if (request.method == 'POST') {
        addCalls++;
        if (failAdd) {
          return _jsonResponse({
            'error': 'Erro ao salvar o favorito.',
          }, status: 503);
        }
        final already = !favorites.add(projectId);
        return _jsonResponse({
          'projectId': projectId,
          'favorited': true,
          if (already) 'alreadyFavorited': true,
        }, status: already ? 200 : 201);
      }

      if (request.method == 'DELETE') {
        removeCalls++;
        if (failRemove) {
          return _jsonResponse({
            'error': 'Erro ao remover o favorito.',
          }, status: 503);
        }
        if (!favorites.remove(projectId)) {
          return _jsonResponse({
            'error': 'Favorito não encontrado.',
          }, status: 404);
        }
        return _jsonResponse(null, status: 204);
      }
    }

    return _jsonResponse({'error': 'not found'}, status: 404);
  }

  String? _tokenOf(http.Request request) {
    for (final entry in request.headers.entries) {
      if (entry.key.toLowerCase() == 'authorization') {
        final value = entry.value.trim();
        if (value.toLowerCase().startsWith('bearer ')) {
          return value.substring(7).trim();
        }
        return value;
      }
    }
    return null;
  }

  http.Response _page(http.Request request, List<Map<String, dynamic>> source) {
    final page = int.tryParse(request.url.queryParameters['page'] ?? '1') ?? 1;
    final limit =
        int.tryParse(request.url.queryParameters['limit'] ?? '10') ?? 10;
    final total = source.length;
    final start = (page - 1) * limit;
    final items = start >= total
        ? <Map<String, dynamic>>[]
        : source.sublist(start, (start + limit).clamp(0, total));
    return _jsonResponse({
      'items': items,
      'page': page,
      'limit': limit,
      'total': total,
      'hasMore': start + items.length < total,
    });
  }
}

List<Map<String, dynamic>> _manyProjects(int count) => [
  for (var i = 1; i <= count; i++)
    {
      'id': 'p$i',
      'name': 'Projeto $i',
      'description': 'Descrição $i',
      'languages': ['Dart'],
      'technologies': ['Flutter'],
      'status': 'planning',
      'ownerId': 'u1',
      'ownerName': 'Ana Souza',
    },
];

class FakeRepository implements ProjectRepository {
  @override
  Future<AppData> load() async => AppData(
    users: const [
      AppUser(id: 'u1', displayName: 'Ana Souza', username: 'ana.souza'),
      AppUser(id: 'u2', displayName: 'Bruno Lima', username: 'bruno.lima'),
    ],
    projects: const [
      Project(
        id: 'p1',
        name: 'Projeto Teste',
        description: 'Descrição do projeto de teste.',
        languages: ['Dart'],
        technologies: ['Flutter'],
        status: ProjectStatus.inDevelopment,
        ownerId: 'u1',
        ownerName: 'Ana Souza',
      ),
      Project(
        id: 'p2',
        name: 'Segundo Projeto',
        description: 'Outra descrição.',
        languages: ['Python'],
        technologies: ['Django'],
        status: ProjectStatus.completed,
        ownerId: 'u2',
        ownerName: 'Bruno Lima',
      ),
    ],
    comments: [
      Comment(
        id: 'c1',
        projectId: 'p1',
        authorId: 'u2',
        authorName: 'Bruno Lima',
        content: 'Comentário inicial.',
        createdAt: DateTime.utc(2026, 9, 2, 14, 30),
      ),
    ],
  );
}

/// Repository whose data loading always fails (used to test the error state).
class FailingRepository implements ProjectRepository {
  @override
  Future<AppData> load() async =>
      throw const DataParseException('Falha simulada ao ler os arquivos.');
}

/// Repository that loads successfully but with no data (empty states).
class EmptyRepository implements ProjectRepository {
  @override
  Future<AppData> load() async =>
      const AppData(users: [], projects: [], comments: []);
}

Future<void> pumpApp(
  WidgetTester tester, [
  ProjectRepository? repository,
  AuthApi? authApi,
  ProjectApi? projectApi,
  CommentApi? commentApi,
  FavoriteApi? favoriteApi,
]) async {
  // Use a tall surface so form screens fit without scrolling in tests.
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    CodeVaultApp(
      repository: repository ?? FakeRepository(),
      authApi: authApi ?? fakeAuthApi(),
      projectApi: projectApi ?? FakeProjectBackend().api,
      commentApi: commentApi ?? FakeCommentBackend().api,
      favoriteApi: favoriteApi ?? FakeFavoriteBackend().api,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> popTopRoute(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(Navigator))).pop();
  await tester.pumpAndSettle();
}

Future<void> login(
  WidgetTester tester,
  String username,
  String password,
) async {
  await tester.tap(find.byKey(const Key('new_project_fab')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('login_username')), username);
  await tester.enterText(find.byKey(const Key('login_password')), password);
  await tester.tap(find.byKey(const Key('login_submit')));
  await tester.pumpAndSettle();
  // Dismiss the post-login screen (New Project) to return to the catalog.
  await popTopRoute(tester);
  // Let the login success snackbar expire so later steps assert fresh UI.
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> logout(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('drawer_logout')));
  await tester.pumpAndSettle();
}

Future<void> openDrawerRoute(WidgetTester tester, Key key) async {
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> fillProjectForm(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const Key('project_name')), name);
  await tester.enterText(
    find.byKey(const Key('project_description')),
    'Descrição nova.',
  );
  await tester.enterText(find.byKey(const Key('project_languages')), 'Dart');
  await tester.enterText(
    find.byKey(const Key('project_technologies')),
    'Flutter',
  );
}

void main() {
  testWidgets('exibe a lista de projetos carregada', (tester) async {
    await pumpApp(tester);

    expect(find.text('Projeto Teste'), findsOneWidget);
    expect(find.text('Segundo Projeto'), findsOneWidget);
  });

  testWidgets('abre os detalhes com todas as informações', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Projeto Teste'));
    await tester.pumpAndSettle();

    expect(find.text('Descrição do projeto de teste.'), findsOneWidget);
    expect(find.text('Dart'), findsWidgets);
    expect(find.text('Flutter'), findsWidgets);
    expect(find.text('Em desenvolvimento'), findsWidgets);
    expect(find.text('Comentário inicial.'), findsOneWidget);
  });

  testWidgets('exige login para cadastrar projeto', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();

    expect(find.text('Acesse sua conta'), findsOneWidget);
  });

  testWidgets('rejeita credenciais inválidas', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('login_username')), 'invalido');
    await tester.enterText(find.byKey(const Key('login_password')), 'errado');
    await tester.tap(find.byKey(const Key('login_submit')));
    await tester.pump();

    expect(find.text('Usuário ou senha inválidos.'), findsOneWidget);
  });

  testWidgets('cadastra um projeto após o login', (tester) async {
    final backend = FakeProjectBackend();
    await pumpApp(tester, null, null, backend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();
    expect(find.text('Novo projeto'), findsWidgets);

    await fillProjectForm(tester, 'Meu Novo App');
    await tester.tap(find.byKey(const Key('project_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('new_project_fab')), findsOneWidget);
    expect(find.text('Projeto cadastrado com sucesso!'), findsOneWidget);
    expect(find.text('Meu Novo App'), findsOneWidget);
    expect(backend.createCalls, 1);
    expect(backend.lastCreateToken, 'fake-token-ana.souza');
    expect(backend.lastCreateSentOwnerId, isFalse);

    // The same project must show up in the owner's "Meus projetos".
    await openDrawerRoute(tester, const Key('drawer_my_projects'));
    expect(find.text('Meu Novo App'), findsOneWidget);
    expect(backend.userProjectsCalls, 1);
  });

  testWidgets('falha na criação exibe erro e mantém o formulário', (
    tester,
  ) async {
    final backend = FakeProjectBackend()..failCreate = true;
    await pumpApp(tester, null, null, backend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();
    await fillProjectForm(tester, 'Projeto Falho');
    await tester.tap(find.byKey(const Key('project_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('project_error')), findsOneWidget);
    expect(find.text('Não foi possível salvar o projeto.'), findsOneWidget);
    expect(find.byKey(const Key('project_submit')), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('project_submit')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('carrega mais projetos ao rolar a lista', (tester) async {
    final backend = FakeProjectBackend(projects: _manyProjects(25));
    await pumpApp(tester, null, null, backend.api);

    expect(backend.listCalls, 1);
    expect(find.text('Projeto 1'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();

    expect(backend.listCalls, greaterThanOrEqualTo(2));
    expect(find.byKey(const Key('load_more_error')), findsNothing);
  });

  testWidgets('erro ao carregar mais permite tentar novamente', (tester) async {
    final backend = FakeProjectBackend(projects: _manyProjects(15));
    await pumpApp(tester, null, null, backend.api);
    backend.failNextList = true;

    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load_more_error')), findsOneWidget);
    expect(
      find.text('Serviço indisponível no momento. Tente novamente mais tarde.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('load_more_retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load_more_error')), findsNothing);
    expect(backend.listCalls, 3);
  });

  testWidgets('falha da API no catálogo exibe tela de erro', (tester) async {
    final backend = FakeProjectBackend()..failNextList = true;
    await pumpApp(tester, null, null, backend.api);

    expect(find.text('Não foi possível carregar'), findsOneWidget);
    expect(
      find.text('Serviço indisponível no momento. Tente novamente mais tarde.'),
      findsOneWidget,
    );
  });

  testWidgets('meus projetos consulta o endpoint autenticado', (tester) async {
    final backend = FakeProjectBackend();
    await pumpApp(tester, null, null, backend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    await openDrawerRoute(tester, const Key('drawer_my_projects'));

    expect(backend.userProjectsCalls, 1);
    expect(find.text('Projeto Teste'), findsOneWidget);
    expect(find.text('Segundo Projeto'), findsNothing);
  });

  testWidgets('logout encerra a sessão e volta a exigir login', (tester) async {
    await pumpApp(tester);
    await login(tester, 'ana.souza', 'test-password-ana');
    await logout(tester);

    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();
    expect(find.text('Acesse sua conta'), findsOneWidget);
  });

  testWidgets('favorita um projeto e lista em Favoritos', (tester) async {
    await pumpApp(tester);
    await login(tester, 'ana.souza', 'test-password-ana');

    await tester.tap(find.byKey(const Key('favorite_p1')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsWidgets);

    await openDrawerRoute(tester, const Key('drawer_favorites'));
    expect(find.text('Projeto Teste'), findsWidgets);
  });

  testWidgets('favoritos são isolados por usuário', (tester) async {
    await pumpApp(tester);
    await login(tester, 'ana.souza', 'test-password-ana');
    await tester.tap(find.byKey(const Key('favorite_p1')));
    await tester.pumpAndSettle();
    await logout(tester);

    await login(tester, 'bruno.lima', 'test-password-bruno');
    await openDrawerRoute(tester, const Key('drawer_favorites'));

    expect(find.text('Você ainda não favoritou projetos'), findsOneWidget);
  });

  testWidgets('erro ao carregar favoritos permite tentar novamente', (
    tester,
  ) async {
    final backend = FakeFavoriteBackend();
    await pumpApp(tester, null, null, null, null, backend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    backend.failNextList = true;
    await openDrawerRoute(tester, const Key('drawer_favorites'));

    expect(find.byKey(const Key('favorites_error')), findsOneWidget);
    expect(
      find.text('Serviço indisponível no momento. Tente novamente mais tarde.'),
      findsOneWidget,
    );

    backend.favoritesByUser['u1'] = {'p1'};
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('favorites_error')), findsNothing);
    expect(find.text('Projeto Teste'), findsOneWidget);
  });

  testWidgets('remover favorito atualiza a tela de favoritos', (tester) async {
    final backend = FakeFavoriteBackend(
      favoritesByUser: {
        'u1': {'p1'},
      },
    );
    await pumpApp(tester, null, null, null, null, backend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    await openDrawerRoute(tester, const Key('drawer_favorites'));
    expect(find.text('Projeto Teste'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsWidgets);

    await tester.tap(find.byKey(const Key('favorite_p1')));
    await tester.pumpAndSettle();

    expect(backend.removeCalls, 1);
    expect(find.text('Projeto Teste'), findsNothing);
    expect(find.text('Você ainda não favoritou projetos'), findsOneWidget);
  });

  testWidgets('carrega mais favoritos ao rolar a lista', (tester) async {
    final projects = _manyProjects(15);
    final backend = FakeFavoriteBackend(
      projects: projects,
      favoritesByUser: {
        'u1': {for (var i = 1; i <= 15; i++) 'p$i'},
      },
    );
    await pumpApp(
      tester,
      null,
      null,
      FakeProjectBackend(projects: projects).api,
      null,
      backend.api,
    );
    await login(tester, 'ana.souza', 'test-password-ana');

    await openDrawerRoute(tester, const Key('drawer_favorites'));
    final callsBeforeScroll = backend.listCalls;

    await tester.drag(find.byType(ListView), const Offset(0, -4000));
    await tester.pumpAndSettle();

    expect(backend.listCalls, greaterThan(callsBeforeScroll));
    expect(find.byKey(const Key('load_more_error')), findsNothing);
  });

  testWidgets('publica comentário autenticado', (tester) async {
    await pumpApp(tester);
    await login(tester, 'ana.souza', 'test-password-ana');

    await tester.tap(find.text('Projeto Teste'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('comment_field')),
      'Ótimo projeto!',
    );
    await tester.tap(find.byKey(const Key('comment_submit')));
    await tester.pumpAndSettle();

    expect(find.text('Comentário publicado.'), findsOneWidget);
    expect(find.text('Ótimo projeto!'), findsOneWidget);
  });

  testWidgets('visitante vê aviso de comentário em vez do formulário', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Projeto Teste'));
    await tester.pumpAndSettle();

    expect(find.text('Comentário inicial.'), findsOneWidget);
    expect(find.text('Entre para comentar neste projeto.'), findsOneWidget);
  });

  testWidgets('exibe carregamento enquanto busca os comentários', (
    tester,
  ) async {
    final commentBackend = FakeCommentBackend()
      ..listDelay = const Duration(milliseconds: 300);
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      CodeVaultApp(
        repository: FakeRepository(),
        authApi: fakeAuthApi(),
        projectApi: FakeProjectBackend().api,
        commentApi: commentBackend.api,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Projeto Teste'));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('comments_loading')), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Comentário inicial.'), findsOneWidget);
  });

  testWidgets('erro ao carregar comentários permite tentar novamente', (
    tester,
  ) async {
    final commentBackend = FakeCommentBackend()..failNextList = true;
    await pumpApp(tester, null, null, null, commentBackend.api);

    await tester.tap(find.text('Projeto Teste'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('comments_error')), findsOneWidget);
    expect(
      find.text('Serviço indisponível no momento. Tente novamente mais tarde.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('comments_retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('comments_error')), findsNothing);
    expect(find.text('Comentário inicial.'), findsOneWidget);
  });

  testWidgets('falha ao publicar comentário exibe erro e mantém o formulário', (
    tester,
  ) async {
    final commentBackend = FakeCommentBackend()..failCreate = true;
    await pumpApp(tester, null, null, null, commentBackend.api);
    await login(tester, 'ana.souza', 'test-password-ana');

    await tester.tap(find.text('Projeto Teste'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('comment_field')),
      'Comentário falho',
    );
    await tester.tap(find.byKey(const Key('comment_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('comment_error')), findsOneWidget);
    expect(
      find.text('Serviço indisponível no momento. Tente novamente mais tarde.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('comment_submit')), findsOneWidget);
    expect(commentBackend.createCalls, 1);
  });

  testWidgets('exibe estado vazio quando não há projetos', (tester) async {
    final emptyBackend = FakeProjectBackend(projects: []);
    await pumpApp(tester, EmptyRepository(), null, emptyBackend.api);

    expect(find.text('Nenhum projeto cadastrado'), findsOneWidget);
  });

  testWidgets(
    'exibe tela de erro com nova tentativa quando o carregamento falha',
    (tester) async {
      await pumpApp(tester, FailingRepository());

      expect(find.text('Não foi possível carregar'), findsOneWidget);
      expect(find.text('Falha simulada ao ler os arquivos.'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
    },
  );

  testWidgets('mostra carregamento e impede login duplicado', (tester) async {
    final completer = Completer<http.Response>();
    var calls = 0;
    final authApi = AuthApi(
      client: ApiClient(
        baseUrl: 'http://test',
        client: MockClient((request) async {
          calls++;
          return completer.future;
        }),
      ),
    );
    await pumpApp(tester, null, authApi);

    await tester.tap(find.byKey(const Key('new_project_fab')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('login_username')),
      'ana.souza',
    );
    await tester.enterText(
      find.byKey(const Key('login_password')),
      'test-password-ana',
    );
    await tester.tap(find.byKey(const Key('login_submit')));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('login_submit')),
    );
    expect(button.onPressed, isNull);

    await tester.tap(
      find.byKey(const Key('login_submit')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(calls, 1);

    completer.complete(
      _jsonResponse({
        'token': 'fake-token',
        'user': {'id': 'u1', 'name': 'Ana Souza', 'username': 'ana.souza'},
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bem-vindo(a), Ana Souza!'), findsOneWidget);
  });
}
