import '../../config/app_config.dart';
import '../../models/comment.dart';
import '../../models/model_parsing.dart';
import '../../models/paged_result.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Comment operations against the comment-service.
///
/// Listing is public. Creating and deleting require the JWT supplied by the
/// session layer; the author is always derived by the backend from that token.
class CommentApi {
  CommentApi({ApiClient? client})
    : _client = client ?? ApiClient(baseUrl: AppConfig.commentBaseUrl);

  final ApiClient _client;

  /// Lists the comments of [projectId], one page at a time.
  Future<PagedResult<Comment>> getComments(
    String projectId, {
    int page = 1,
    int limit = 10,
  }) async {
    final response = await _client.get(
      '/projects/${Uri.encodeComponent(projectId)}/comments',
      query: {'page': '$page', 'limit': '$limit'},
    );
    return _parsePage(response);
  }

  /// Creates a comment on [projectId].
  ///
  /// Only [content] is sent: the author is derived by the backend from [token].
  Future<Comment> createComment(
    String projectId, {
    required String content,
    required String token,
  }) async {
    final response = await _client.post(
      '/projects/${Uri.encodeComponent(projectId)}/comments',
      token: token,
      body: {'content': content},
    );
    return _parseComment(response);
  }

  /// Deletes the comment identified by [commentId].
  ///
  /// The backend only allows the author to delete; a forbidden request surfaces
  /// as an [ApiException] with status 403.
  Future<void> deleteComment(String commentId, {required String token}) async {
    await _client.delete(
      '/comments/${Uri.encodeComponent(commentId)}',
      token: token,
    );
  }

  PagedResult<Comment> _parsePage(Object? response) {
    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de comentários inválida.',
      );
    }

    try {
      return PagedResult<Comment>.fromJson(json, Comment.fromJson);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de comentários inválida.',
        cause: error,
      );
    }
  }

  Comment _parseComment(Object? response) {
    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse('Resposta de comentário inválida.');
    }

    try {
      return Comment.fromJson(json);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de comentário inválida.',
        cause: error,
      );
    }
  }

  Map<String, dynamic>? _asJsonMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return null;
  }
}
