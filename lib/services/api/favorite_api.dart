import '../../config/app_config.dart';
import '../../models/model_parsing.dart';
import '../../models/paged_result.dart';
import '../../models/project.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Favorite operations against the favorite-service.
///
/// Every operation is protected and receives the JWT supplied by the session
/// layer. The user is identified by that token; the listing endpoint additionally
/// receives the user id in the path.
class FavoriteApi {
  FavoriteApi({ApiClient? client})
    : _client = client ?? ApiClient(baseUrl: AppConfig.favoriteBaseUrl);

  final ApiClient _client;

  /// Lists the favorite projects of [userId], one page at a time.
  Future<PagedResult<Project>> getFavorites(
    String userId, {
    int page = 1,
    int limit = 10,
    required String token,
  }) async {
    final response = await _client.get(
      '/users/${Uri.encodeComponent(userId)}/favorites',
      query: {'page': '$page', 'limit': '$limit'},
      token: token,
    );
    return _parsePage(response);
  }

  /// Returns whether [projectId] is currently favorited by the token's user.
  Future<bool> getFavoriteStatus(
    String projectId, {
    required String token,
  }) async {
    final response = await _client.get(
      '/projects/${Uri.encodeComponent(projectId)}/favorites/status',
      token: token,
    );
    return _requireFavorited(response);
  }

  /// Adds [projectId] to the token user's favorites.
  ///
  /// The backend is idempotent: adding an already-favorited project answers
  /// 200 with `alreadyFavorited: true` instead of failing. Both a fresh 201 and
  /// that idempotent 200 resolve to `true`.
  Future<bool> addFavorite(String projectId, {required String token}) async {
    final response = await _client.post(
      '/projects/${Uri.encodeComponent(projectId)}/favorites',
      token: token,
    );
    return _requireFavorited(response);
  }

  /// Removes [projectId] from the token user's favorites.
  Future<void> removeFavorite(String projectId, {required String token}) async {
    await _client.delete(
      '/projects/${Uri.encodeComponent(projectId)}/favorites',
      token: token,
    );
  }

  PagedResult<Project> _parsePage(Object? response) {
    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de favoritos inválida.',
      );
    }

    try {
      return PagedResult<Project>.fromJson(json, Project.fromJson);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de favoritos inválida.',
        cause: error,
      );
    }
  }

  bool _requireFavorited(Object? response) {
    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse('Resposta de favorito inválida.');
    }

    final favorited = json['favorited'];
    if (favorited is bool) {
      return favorited;
    }
    throw ApiException.invalidResponse('Resposta de favorito inválida.');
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
