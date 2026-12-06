import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/favorite_api.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

FavoriteApi buildApi(MockClient client) {
  return FavoriteApi(
    client: ApiClient(baseUrl: 'http://test', client: client),
  );
}

Map<String, dynamic> projectJson(String id) {
  return {
    'id': id,
    'name': 'Projeto $id',
    'description': 'Descrição $id',
    'languages': ['Dart'],
    'technologies': ['Flutter'],
    'status': 'planning',
    'ownerId': 'u1',
    'ownerName': 'Ana Souza',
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
  group('FavoriteApi.getFavorites', () {
    test('envia paginação, usuário e JWT e desserializa projetos', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return pageResponse(
            [projectJson('p1'), projectJson('p2')],
            page: 2,
            limit: 5,
            total: 12,
            hasMore: true,
          );
        }),
      );

      final result = await api.getFavorites(
        'u1',
        page: 2,
        limit: 5,
        token: 'jwt-token',
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/users/u1/favorites');
      expect(captured.url.queryParameters, {'page': '2', 'limit': '5'});
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(result.items.map((p) => p.id), ['p1', 'p2']);
      expect(result.items.first.ownerName, 'Ana Souza');
      expect(result.items.first.languages, ['Dart']);
      expect(result.items.first.technologies, ['Flutter']);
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

      final result = await api.getFavorites('u1', token: 'jwt-token');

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
        api.getFavorites('u1', token: 'jwt-token'),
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
        api.getFavorites('u1', token: 'jwt-token'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.network,
          ),
        ),
      );
    });

    test('erro HTTP do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Você não tem permissão para acessar favoritos de outro usuário.',
          }, status: 403);
        }),
      );

      await expectLater(
        api.getFavorites('u2', token: 'jwt-token'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having(
                (e) => e.message,
                'message',
                'Você não tem permissão para acessar favoritos de outro usuário.',
              ),
        ),
      );
    });
  });

  group('FavoriteApi.getFavoriteStatus', () {
    test('consulta o status com JWT', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse({'projectId': 'p1', 'favorited': true});
        }),
      );

      final favorited = await api.getFavoriteStatus('p1', token: 'jwt-token');

      expect(favorited, isTrue);
      expect(captured.method, 'GET');
      expect(captured.url.path, '/projects/p1/favorites/status');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
    });

    test('retorna false quando não favoritado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'projectId': 'p1', 'favorited': false});
        }),
      );

      expect(await api.getFavoriteStatus('p1', token: 'jwt-token'), isFalse);
    });

    test('resposta sem favorited é inválida', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'projectId': 'p1'});
        }),
      );

      await expectLater(
        api.getFavoriteStatus('p1', token: 'jwt-token'),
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

  group('FavoriteApi.addFavorite', () {
    test('envia POST autenticado e retorna favorited', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse({
            'projectId': 'p1',
            'favorited': true,
          }, status: 201);
        }),
      );

      final favorited = await api.addFavorite('p1', token: 'jwt-token');

      expect(favorited, isTrue);
      expect(captured.method, 'POST');
      expect(captured.url.path, '/projects/p1/favorites');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(captured.body, isEmpty);
    });

    test('adição idempotente com alreadyFavorited não é erro', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'projectId': 'p1',
            'favorited': true,
            'alreadyFavorited': true,
          });
        }),
      );

      expect(await api.addFavorite('p1', token: 'jwt-token'), isTrue);
    });

    test('erro HTTP do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Projeto não encontrado.',
          }, status: 404);
        }),
      );

      await expectLater(
        api.addFavorite('p1', token: 'jwt-token'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'Projeto não encontrado.'),
        ),
      );
    });
  });

  group('FavoriteApi.removeFavorite', () {
    test('envia DELETE autenticado para o projeto', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse(null, status: 204);
        }),
      );

      await api.removeFavorite('p1', token: 'jwt-token');

      expect(captured.method, 'DELETE');
      expect(captured.url.path, '/projects/p1/favorites');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
    });

    test('404 do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Favorito não encontrado.',
          }, status: 404);
        }),
      );

      await expectLater(
        api.removeFavorite('p1', token: 'jwt-token'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', 'Favorito não encontrado.'),
        ),
      );
    });
  });
}
