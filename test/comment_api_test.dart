import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/comment_api.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

CommentApi buildApi(MockClient client) {
  return CommentApi(
    client: ApiClient(baseUrl: 'http://test', client: client),
  );
}

Map<String, dynamic> commentJson(
  String id, {
  String projectId = 'p1',
  String authorId = 'u2',
  String authorName = 'Bruno Lima',
}) {
  return {
    'id': id,
    'projectId': projectId,
    'authorId': authorId,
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

String? headerOf(http.Request request, String name) {
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value;
    }
  }
  return null;
}

void main() {
  group('CommentApi.getComments', () {
    test('envia paginação sem JWT e desserializa authorName', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return pageResponse(
            [commentJson('c1'), commentJson('c2', authorName: 'Carla Mendes')],
            page: 2,
            limit: 5,
            total: 12,
            hasMore: true,
          );
        }),
      );

      final result = await api.getComments('p1', page: 2, limit: 5);

      expect(captured.method, 'GET');
      expect(captured.url.path, '/projects/p1/comments');
      expect(captured.url.queryParameters, {'page': '2', 'limit': '5'});
      expect(headerOf(captured, 'authorization'), isNull);
      expect(result.items.map((c) => c.id), ['c1', 'c2']);
      expect(result.items.first.authorName, 'Bruno Lima');
      expect(result.items.first.createdAt, DateTime.utc(2026, 9, 2, 14, 30));
      expect(result.page, 2);
      expect(result.limit, 5);
      expect(result.total, 12);
      expect(result.hasMore, isTrue);
    });

    test('aceita lista vazia', () async {
      final api = buildApi(
        MockClient((request) async {
          return pageResponse([], total: 0, hasMore: false);
        }),
      );

      final result = await api.getComments('p1');

      expect(result.items, isEmpty);
      expect(result.total, 0);
      expect(result.hasMore, isFalse);
    });

    test('converte listagem inválida em invalidResponse', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'page': 1});
        }),
      );

      await expectLater(
        api.getComments('p1'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.invalidResponse,
          ),
        ),
      );
    });

    test('converte falha de conexão em ApiException.network', () async {
      final api = buildApi(
        MockClient((request) async {
          throw http.ClientException('sem rede', request.url);
        }),
      );

      await expectLater(
        api.getComments('p1'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.network,
          ),
        ),
      );
    });
  });

  group('CommentApi.createComment', () {
    test('envia JWT e somente content no corpo', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse(commentJson('server-1'), status: 201);
        }),
      );

      final comment = await api.createComment(
        'p1',
        content: 'Meu comentário',
        token: 'jwt-token',
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(captured.method, 'POST');
      expect(captured.url.path, '/projects/p1/comments');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(body, {'content': 'Meu comentário'});
      expect(body.containsKey('authorId'), isFalse);
      expect(comment.id, 'server-1');
      expect(comment.authorName, 'Bruno Lima');
    });

    test('erro HTTP do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Campo "content" é obrigatório.',
          }, status: 400);
        }),
      );

      await expectLater(
        api.createComment('p1', content: '', token: 'jwt-token'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having(
                (e) => e.message,
                'message',
                'Campo "content" é obrigatório.',
              ),
        ),
      );
    });
  });

  group('CommentApi.deleteComment', () {
    test('envia DELETE autenticado para o id do comentário', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse(null, status: 204);
        }),
      );

      await api.deleteComment('c99', token: 'jwt-token');

      expect(captured.method, 'DELETE');
      expect(captured.url.path, '/comments/c99');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
    });

    test('403 do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Você não tem permissão para excluir este comentário.',
          }, status: 403);
        }),
      );

      await expectLater(
        api.deleteComment('c1', token: 'jwt-token'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having(
                (e) => e.message,
                'message',
                'Você não tem permissão para excluir este comentário.',
              ),
        ),
      );
    });
  });
}
