import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/auth_api.dart';
import 'package:codevault/services/api/comment_api.dart';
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

Map<String, dynamic> commentJson(
  String id, {
  String projectId = 'p1',
  String authorName = 'Bruno Lima',
}) {
  return {
    'id': id,
    'projectId': projectId,
    'authorId': 'u2',
    'authorName': authorName,
    'content': 'Conteúdo $id',
    'createdAt': '2026-09-02T14:30:00Z',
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

CommentApi commentApiWith(MockClient client) {
  return CommentApi(
    client: ApiClient(baseUrl: 'http://comments', client: client),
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
  required CommentApi commentApi,
  AuthApi? authApi,
  TokenStore? tokenStore,
  int commentsPageSize = 2,
}) {
  return AppState(
    repository: const EmptyRepository(),
    commentApi: commentApi,
    favoriteApi: emptyFavoriteApi(),
    authApi: authApi ?? fakeAuthApi(),
    tokenStore: tokenStore ?? InMemoryTokenStore(),
    commentsPageSize: commentsPageSize,
  );
}

void main() {
  group('AppState comments isolation', () {
    test('mantém comentários e estados separados por projeto', () async {
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            if (request.url.path == '/projects/p1/comments') {
              return pageResponse([commentJson('c1', projectId: 'p1')]);
            }
            if (request.url.path == '/projects/p2/comments') {
              return jsonResponse({
                'error': 'Erro ao consultar o banco de dados.',
              }, status: 503);
            }
            return pageResponse([]);
          }),
        ),
      );

      await state.loadComments('p1');
      await state.loadComments('p2');

      expect(state.commentsFor('p1').map((c) => c.id), ['c1']);
      expect(state.commentsError('p1'), isNull);
      expect(state.commentsFor('p2'), isEmpty);
      expect(
        state.commentsError('p2'),
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
    });
  });

  group('AppState comments pagination', () {
    test('carrega a primeira página e a próxima sem duplicar', () async {
      final pages = <String?>[];
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            final page = request.url.queryParameters['page'];
            pages.add(page);
            if (page == '2') {
              return pageResponse(
                [
                  commentJson('c2', projectId: 'p1'),
                  commentJson('c3', projectId: 'p1'),
                ],
                page: 2,
                limit: 2,
                total: 3,
                hasMore: false,
              );
            }
            return pageResponse(
              [
                commentJson('c1', projectId: 'p1'),
                commentJson('c2', projectId: 'p1'),
              ],
              page: 1,
              limit: 2,
              total: 3,
              hasMore: true,
            );
          }),
        ),
      );

      await state.loadComments('p1');
      expect(state.hasMoreComments('p1'), isTrue);

      await state.loadMoreComments('p1');

      expect(state.commentsFor('p1').map((c) => c.id), ['c1', 'c2', 'c3']);
      expect(state.hasMoreComments('p1'), isFalse);
      expect(pages, ['1', '2']);
    });

    test('não dispara requisições simultâneas de próxima página', () async {
      final completer = Completer<http.Response>();
      var page2Calls = 0;
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            if (request.url.queryParameters['page'] == '2') {
              page2Calls++;
              return completer.future;
            }
            return pageResponse(
              [commentJson('c1', projectId: 'p1')],
              page: 1,
              limit: 2,
              total: 2,
              hasMore: true,
            );
          }),
        ),
      );

      await state.loadComments('p1');
      final first = state.loadMoreComments('p1');
      final second = state.loadMoreComments('p1');
      await second;
      await Future<void>.delayed(Duration.zero);

      expect(page2Calls, 1);
      expect(state.isLoadingMoreComments('p1'), isTrue);

      completer.complete(
        pageResponse(
          [
            commentJson('c1', projectId: 'p1'),
            commentJson('c2', projectId: 'p1'),
          ],
          page: 2,
          limit: 2,
          total: 2,
          hasMore: false,
        ),
      );
      await first;

      expect(state.commentsFor('p1').map((c) => c.id), ['c1', 'c2']);
      expect(state.isLoadingMoreComments('p1'), isFalse);
    });

    test('erro na próxima página pode ser tentado novamente', () async {
      var page2Attempts = 0;
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            if (request.url.queryParameters['page'] == '2') {
              page2Attempts++;
              if (page2Attempts == 1) {
                return jsonResponse({
                  'error': 'Erro ao consultar o banco de dados.',
                }, status: 503);
              }
              return pageResponse(
                [commentJson('c2', projectId: 'p1')],
                page: 2,
                limit: 2,
                total: 2,
                hasMore: false,
              );
            }
            return pageResponse(
              [commentJson('c1', projectId: 'p1')],
              page: 1,
              limit: 2,
              total: 2,
              hasMore: true,
            );
          }),
        ),
      );

      await state.loadComments('p1');
      await state.loadMoreComments('p1');

      expect(
        state.commentsLoadMoreError('p1'),
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );

      await state.loadMoreComments('p1');

      expect(state.commentsLoadMoreError('p1'), isNull);
      expect(state.commentsFor('p1').map((c) => c.id), ['c1', 'c2']);
      expect(page2Attempts, 2);
    });
  });

  group('AppState comment creation', () {
    test('envia JWT, somente content e usa authorName do backend', () async {
      late http.Request captured;
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              captured = request;
              return jsonResponse(
                commentJson('server-1', authorName: 'Ana Souza'),
                status: 201,
              );
            }
            return pageResponse([]);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');
      final comment = await state.addComment(
        projectId: 'p1',
        content: 'Meu comentário',
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(captured.url.path, '/projects/p1/comments');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(body, {'content': 'Meu comentário'});
      expect(body.containsKey('authorId'), isFalse);
      expect(comment.authorName, 'Ana Souza');
      expect(state.commentsFor('p1').single.id, 'server-1');
    });

    test('não publica sem autenticação', () async {
      var calls = 0;
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            calls++;
            return pageResponse([]);
          }),
        ),
      );

      await expectLater(
        state.addComment(projectId: 'p1', content: 'Oi'),
        throwsA(isA<StateError>()),
      );
      expect(calls, 0);
    });

    test('erro do backend não altera a lista local', () async {
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            if (request.method == 'POST') {
              return jsonResponse({
                'error': 'Campo "content" é obrigatório.',
              }, status: 400);
            }
            return pageResponse([commentJson('c1', projectId: 'p1')]);
          }),
        ),
      );

      await state.login('ana.souza', 'test-password-ana');
      await state.loadComments('p1');

      await expectLater(
        state.addComment(projectId: 'p1', content: ''),
        throwsA(
          isA<ApiException>().having((e) => e.statusCode, 'statusCode', 400),
        ),
      );

      expect(state.commentsFor('p1').map((c) => c.id), ['c1']);
    });
  });

  group('AppState comments errors', () {
    test('erro inicial expõe mensagem e nova tentativa recupera', () async {
      var attempts = 0;
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            attempts++;
            if (attempts == 1) {
              return jsonResponse({
                'error': 'Erro ao consultar o banco de dados.',
              }, status: 503);
            }
            return pageResponse([commentJson('c1', projectId: 'p1')]);
          }),
        ),
      );

      await state.loadComments('p1');

      expect(
        state.commentsError('p1'),
        'Serviço indisponível no momento. Tente novamente mais tarde.',
      );
      expect(state.commentsFor('p1'), isEmpty);

      await state.loadComments('p1');

      expect(state.commentsError('p1'), isNull);
      expect(state.commentsFor('p1').map((c) => c.id), ['c1']);
      expect(attempts, 2);
    });

    test('lista vazia não é erro', () async {
      final state = buildState(
        commentApi: commentApiWith(
          MockClient((request) async {
            return pageResponse([]);
          }),
        ),
      );

      await state.loadComments('p1');

      expect(state.commentsFor('p1'), isEmpty);
      expect(state.commentsError('p1'), isNull);
      expect(state.hasMoreComments('p1'), isFalse);
    });
  });
}
