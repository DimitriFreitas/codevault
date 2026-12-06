/// Classifies why an [ApiException] was thrown.
enum ApiErrorType {
  /// The server answered with a non-2xx HTTP status.
  http,

  /// The connection could not be established or was interrupted.
  network,

  /// The request exceeded the configured timeout.
  timeout,

  /// The server answered with a body that is not valid/expected JSON.
  invalidResponse,
}

/// Error raised by [ApiClient] for any failed HTTP interaction.
///
/// Carries the HTTP status, the backend-provided message (when present), the
/// raw response body and the underlying cause so callers can log or present
/// useful diagnostics instead of swallowing information.
class ApiException implements Exception {
  ApiException({
    required this.message,
    required this.type,
    this.statusCode,
    this.backendMessage,
    this.rawBody,
    this.cause,
  });

  /// Effective, human-readable error message.
  final String message;

  /// Category of the failure.
  final ApiErrorType type;

  /// HTTP status code, when the failure came from an actual response.
  final int? statusCode;

  /// Message extracted from the backend error payload (e.g. `{"error": ...}`).
  final String? backendMessage;

  /// Raw response body, kept for diagnostics.
  final String? rawBody;

  /// Underlying exception or error, when available.
  final Object? cause;

  bool get isClientError =>
      statusCode != null && statusCode! >= 400 && statusCode! < 500;

  bool get isServerError => statusCode != null && statusCode! >= 500;

  bool get isUnauthorized => statusCode == 401;

  bool get isForbidden => statusCode == 403;

  bool get isNotFound => statusCode == 404;

  factory ApiException.http(
    int statusCode,
    String message, {
    String? backendMessage,
    String? rawBody,
    Object? cause,
  }) {
    return ApiException(
      message: message,
      type: ApiErrorType.http,
      statusCode: statusCode,
      backendMessage: backendMessage,
      rawBody: rawBody,
      cause: cause,
    );
  }

  factory ApiException.network(String message, {Object? cause}) {
    return ApiException(
      message: message,
      type: ApiErrorType.network,
      cause: cause,
    );
  }

  factory ApiException.timeout(String message, {Object? cause}) {
    return ApiException(
      message: message,
      type: ApiErrorType.timeout,
      cause: cause,
    );
  }

  factory ApiException.invalidResponse(
    String message, {
    int? statusCode,
    String? rawBody,
    Object? cause,
  }) {
    return ApiException(
      message: message,
      type: ApiErrorType.invalidResponse,
      statusCode: statusCode,
      rawBody: rawBody,
      cause: cause,
    );
  }

  @override
  String toString() {
    final buffer = StringBuffer('ApiException(${type.name}');
    if (statusCode != null) {
      buffer.write(', statusCode: $statusCode');
    }
    buffer.write(', message: $message');
    if (backendMessage != null && backendMessage != message) {
      buffer.write(', backendMessage: $backendMessage');
    }
    if (rawBody != null && rawBody!.isNotEmpty) {
      buffer.write(', rawBody: $rawBody');
    }
    if (cause != null) {
      buffer.write(', cause: $cause');
    }
    buffer.write(')');
    return buffer.toString();
  }
}
