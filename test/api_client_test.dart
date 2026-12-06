import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:codevault/services/api/api_client.dart';
import 'package:codevault/services/api/api_exception.dart';

http.Response jsonResponse(Object? body, {int status = 200}) {
  final encoded = body == null ? '' : jsonEncode(body);
  return http.Response.bytes(
    utf8.encode(encoded),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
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

void main() {
  group('ApiClient GET', () {
    test('retorna JSON válido e monta a URL com query', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return jsonResponse({
          'items': [],
          'page': 1,
          'limit': 10,
          'total': 0,
          'hasMore': false,
        });
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      final result = await api.get(
        '/projects',
        query: {'page': '1', 'limit': '10'},
      );

      expect(captured.method, 'GET');
      expect(captured.url.path, '/projects');
      expect(captured.url.queryParameters, {'page': '1', 'limit': '10'});
      expect(result, isA<Map<String, dynamic>>());
      expect((result as Map)['total'], 0);
    });

    test('decodifica corretamente respostas UTF-8', () async {
      final client = MockClient((request) async {
        return http.Response.bytes(
          utf8.encode('{"name":"Ação ção — coração"}'),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      final result = await api.get('/x');

      expect((result as Map)['name'], 'Ação ção — coração');
    });

    test('lança invalidResponse para JSON malformado', () async {
      final client = MockClient((request) async {
        return http.Response.bytes(utf8.encode('isto não é json'), 200);
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      await expectLater(
        api.get('/x'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.invalidResponse)
              .having((e) => e.statusCode, 'statusCode', 200)
              .having((e) => e.rawBody, 'rawBody', contains('isto não é json')),
        ),
      );
    });
  });

  group('ApiClient POST', () {
    test('envia corpo JSON com Content-Type e devolve resposta', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return jsonResponse({'id': 'p1', 'name': 'Ação'}, status: 201);
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      final result = await api.post(
        '/projects',
        body: {
          'name': 'Ação',
          'languages': ['Dart'],
        },
      );

      expect(captured.method, 'POST');
      expect(headerOf(captured, 'content-type'), contains('application/json'));
      expect(jsonDecode(captured.body), {
        'name': 'Ação',
        'languages': ['Dart'],
      });
      expect((result as Map)['id'], 'p1');
    });
  });

  group('ApiClient DELETE', () {
    test('retorna null para resposta 204 sem corpo', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response('', 204);
      });
      final api = ApiClient(baseUrl: 'http://localhost:5005', client: client);

      final result = await api.delete('/projects/p1/favorites');

      expect(captured.method, 'DELETE');
      expect(result, isNull);
    });
  });

  group('ApiClient autenticação', () {
    test('envia Authorization Bearer quando o token é informado', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return jsonResponse({'favorited': true});
      });
      final api = ApiClient(baseUrl: 'http://localhost:5005', client: client);

      await api.get('/projects/p1/favorites/status', token: 'abc.def.ghi');

      expect(headerOf(captured, 'authorization'), 'Bearer abc.def.ghi');
    });

    test('não envia Authorization quando não há token', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return jsonResponse({'ok': true});
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      await api.get('/projects');

      expect(headerOf(captured, 'authorization'), isNull);
    });
  });

  group('ApiClient erros HTTP', () {
    for (final status in [400, 401, 403, 404, 503]) {
      test(
        'converte HTTP $status em ApiException com mensagem do backend',
        () async {
          final client = MockClient((request) async {
            return jsonResponse({'error': 'falha $status'}, status: status);
          });
          final api = ApiClient(
            baseUrl: 'http://localhost:5002',
            client: client,
          );

          await expectLater(
            api.get('/x'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.type, 'type', ApiErrorType.http)
                  .having((e) => e.statusCode, 'statusCode', status)
                  .having((e) => e.message, 'message', 'falha $status')
                  .having(
                    (e) => e.backendMessage,
                    'backendMessage',
                    'falha $status',
                  ),
            ),
          );
        },
      );
    }

    test('usa mensagem padrão quando o corpo de erro não é JSON', () async {
      final client = MockClient((request) async {
        return http.Response('<html>erro</html>', 503);
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      await expectLater(
        api.get('/x'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 503)
              .having((e) => e.message, 'message', 'Serviço indisponível.')
              .having((e) => e.rawBody, 'rawBody', contains('erro')),
        ),
      );
    });
  });

  group('ApiClient falhas de transporte', () {
    test('converte timeout em ApiException.timeout', () async {
      final client = MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return jsonResponse({'ok': true});
      });
      final api = ApiClient(
        baseUrl: 'http://localhost:5002',
        client: client,
        timeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        api.get('/slow'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.type,
            'type',
            ApiErrorType.timeout,
          ),
        ),
      );
    });

    test('converte falha de conexão em ApiException.network', () async {
      final client = MockClient((request) async {
        throw http.ClientException('sem rede', request.url);
      });
      final api = ApiClient(baseUrl: 'http://localhost:5002', client: client);

      await expectLater(
        api.get('/x'),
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
}
