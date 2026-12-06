import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/models/project.dart';
import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';
import 'package:codevault/services/api/project_api.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

ProjectApi buildApi(MockClient client) {
  return ProjectApi(
    client: ApiClient(baseUrl: 'http://test', client: client),
  );
}

Map<String, dynamic> projectJson(
  String id, {
  String ownerId = 'u1',
  String ownerName = 'Ana Souza',
}) {
  return {
    'id': id,
    'name': 'Projeto $id',
    'description': 'Descrição $id',
    'languages': ['Dart'],
    'technologies': ['Flutter'],
    'status': 'planning',
    'ownerId': ownerId,
    'ownerName': ownerName,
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
  group('ProjectApi.getProjects', () {
    test('envia paginação e desserializa itens com ownerName', () async {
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

      final result = await api.getProjects(page: 2, limit: 5);

      expect(captured.method, 'GET');
      expect(captured.url.path, '/projects');
      expect(captured.url.queryParameters, {'page': '2', 'limit': '5'});
      expect(headerOf(captured, 'authorization'), isNull);
      expect(result.items.map((p) => p.id), ['p1', 'p2']);
      expect(result.items.first.ownerName, 'Ana Souza');
      expect(result.page, 2);
      expect(result.limit, 5);
      expect(result.total, 12);
      expect(result.hasMore, isTrue);
    });

    test('converte listagem inválida em invalidResponse', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'page': 1});
        }),
      );

      await expectLater(
        api.getProjects(),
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
        api.getProjects(),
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

  group('ProjectApi.getProjectById', () {
    test('busca o projeto pelo id', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse(projectJson('p7'));
        }),
      );

      final project = await api.getProjectById('p7');

      expect(captured.url.path, '/projects/p7');
      expect(project.id, 'p7');
      expect(project.ownerId, 'u1');
    });

    test('404 vira ApiException com status e mensagem do backend', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({
            'error': 'Projeto não encontrado.',
          }, status: 404);
        }),
      );

      try {
        await api.getProjectById('missing');
        fail('deveria lançar ApiException');
      } on ApiException catch (error) {
        expect(error.statusCode, 404);
        expect(error.message, 'Projeto não encontrado.');
        expect(error.backendMessage, 'Projeto não encontrado.');
      }
    });
  });

  group('ProjectApi.getUserProjects', () {
    test('envia o bearer token e o id do usuário', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return pageResponse([projectJson('p1')]);
        }),
      );

      final result = await api.getUserProjects(
        'u1',
        page: 1,
        limit: 10,
        token: 'jwt-token',
      );

      expect(captured.url.path, '/users/u1/projects');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(result.items.single.id, 'p1');
    });
  });

  group('ProjectApi.createProject', () {
    test('envia token e corpo sem ownerId', () async {
      late http.Request captured;
      final api = buildApi(
        MockClient((request) async {
          captured = request;
          return jsonResponse(projectJson('server-1'), status: 201);
        }),
      );

      final project = await api.createProject(
        name: 'Novo',
        description: 'Descrição',
        languages: ['Dart'],
        technologies: ['Flutter'],
        status: ProjectStatus.inDevelopment,
        token: 'jwt-token',
      );

      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(captured.method, 'POST');
      expect(captured.url.path, '/projects');
      expect(headerOf(captured, 'authorization'), 'Bearer jwt-token');
      expect(body.containsKey('ownerId'), isFalse);
      expect(body['name'], 'Novo');
      expect(body['status'], 'inDevelopment');
      expect(body['languages'], ['Dart']);
      expect(body['technologies'], ['Flutter']);
      expect(project.id, 'server-1');
    });

    test('erro HTTP do backend é propagado', () async {
      final api = buildApi(
        MockClient((request) async {
          return jsonResponse({'error': 'Dados inválidos.'}, status: 400);
        }),
      );

      await expectLater(
        api.createProject(
          name: 'Novo',
          description: 'Descrição',
          languages: ['Dart'],
          technologies: ['Flutter'],
          status: ProjectStatus.planning,
          token: 'jwt-token',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', 'Dados inválidos.'),
        ),
      );
    });
  });
}
