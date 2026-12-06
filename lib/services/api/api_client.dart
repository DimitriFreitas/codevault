import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

/// Reusable HTTP client for the CodeVault backend services.
///
/// Wraps an injectable [http.Client], decodes UTF-8 JSON, adds the bearer
/// token only when supplied, and converts every failure mode into an
/// [ApiException] with diagnostic details.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  /// Base URL of the target service, e.g. `http://localhost:5002`.
  final String baseUrl;

  /// Maximum time to wait for a complete request/response exchange.
  final Duration timeout;

  final http.Client _client;

  /// Performs a GET request and returns the decoded JSON body (`null` when the
  /// response body is empty).
  Future<Object?> get(
    String path, {
    Map<String, String>? query,
    String? token,
  }) {
    return _send('GET', path, query: query, token: token);
  }

  /// Performs a POST request, JSON-encoding [body] when provided.
  Future<Object?> post(
    String path, {
    Object? body,
    Map<String, String>? query,
    String? token,
  }) {
    return _send('POST', path, body: body, query: query, token: token);
  }

  /// Performs a DELETE request.
  Future<Object?> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
    String? token,
  }) {
    return _send('DELETE', path, body: body, query: query, token: token);
  }

  /// Closes the underlying client and releases its resources.
  void close() => _client.close();

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    String? token,
  }) async {
    final uri = _buildUri(path, query);
    final normalizedToken = token?.trim();
    final hasToken = normalizedToken != null && normalizedToken.isNotEmpty;

    final headers = <String, String>{'Accept': 'application/json'};
    if (hasToken) {
      headers['Authorization'] = 'Bearer $normalizedToken';
    }

    String? payload;
    if (body != null) {
      try {
        payload = jsonEncode(body);
      } catch (error) {
        throw ApiException.invalidResponse(
          'Não foi possível serializar o corpo da requisição.',
          cause: error,
        );
      }
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }

    final request = http.Request(method, uri);
    request.headers.addAll(headers);
    if (payload != null) {
      request.bodyBytes = utf8.encode(payload);
    }

    final http.Response response;
    try {
      response = await (() async {
        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      })().timeout(timeout);
    } on TimeoutException catch (error) {
      throw ApiException.timeout(
        'A requisição excedeu o tempo limite de ${timeout.inSeconds}s.',
        cause: error,
      );
    } on http.ClientException catch (error) {
      throw ApiException.network(
        'Não foi possível conectar ao servidor.',
        cause: error,
      );
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException.network(
        'Falha de conexão ao acessar o servidor.',
        cause: error,
      );
    }

    return _decodeResponse(response);
  }

  Uri _buildUri(String path, Map<String, String>? query) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    var uri = Uri.parse('$baseUrl$normalizedPath');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    return uri;
  }

  Object? _decodeResponse(http.Response response) {
    final statusCode = response.statusCode;
    final rawBody = utf8.decode(response.bodyBytes, allowMalformed: true);
    final trimmed = rawBody.trim();
    final isSuccess = statusCode >= 200 && statusCode < 300;

    if (trimmed.isEmpty) {
      if (isSuccess) {
        return null;
      }
      throw ApiException.http(
        statusCode,
        _fallbackMessage(statusCode),
        rawBody: rawBody,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException catch (error) {
      if (isSuccess) {
        throw ApiException.invalidResponse(
          'Resposta inválida do servidor: JSON malformado.',
          statusCode: statusCode,
          rawBody: rawBody,
          cause: error,
        );
      }
      throw ApiException.http(
        statusCode,
        _fallbackMessage(statusCode),
        rawBody: rawBody,
        cause: error,
      );
    }

    if (isSuccess) {
      return decoded;
    }

    final backendMessage = _extractBackendMessage(decoded);
    throw ApiException.http(
      statusCode,
      backendMessage ?? _fallbackMessage(statusCode),
      backendMessage: backendMessage,
      rawBody: rawBody,
    );
  }

  String? _extractBackendMessage(Object? decoded) {
    if (decoded is Map) {
      for (final key in const ['error', 'message']) {
        final value = decoded[key];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }
    return null;
  }

  String _fallbackMessage(int statusCode) {
    switch (statusCode) {
      case 400:
        return 'Requisição inválida.';
      case 401:
        return 'Não autorizado.';
      case 403:
        return 'Acesso negado.';
      case 404:
        return 'Recurso não encontrado.';
      case 500:
        return 'Erro interno do servidor.';
      case 503:
        return 'Serviço indisponível.';
      default:
        return 'Erro HTTP $statusCode.';
    }
  }
}
