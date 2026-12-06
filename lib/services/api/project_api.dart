import '../../config/app_config.dart';
import '../../models/model_parsing.dart';
import '../../models/paged_result.dart';
import '../../models/project.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Project operations against the project-service.
///
/// Public reads (catalog and project details) do not require authentication.
/// The author's projects and project creation are protected and receive the
/// JWT supplied by the session layer.
class ProjectApi {
  ProjectApi({ApiClient? client})
    : _client = client ?? ApiClient(baseUrl: AppConfig.projectBaseUrl);

  final ApiClient _client;

  /// Lists the public catalog, one page at a time.
  Future<PagedResult<Project>> getProjects({int page = 1, int limit = 10}) {
    return _fetchPage('/projects', page: page, limit: limit);
  }

  /// Fetches a single project by [id].
  Future<Project> getProjectById(String id) async {
    final response = await _client.get('/projects/${Uri.encodeComponent(id)}');
    return _parseProject(response);
  }

  /// Lists the projects owned by [userId]. Requires a valid [token].
  Future<PagedResult<Project>> getUserProjects(
    String userId, {
    int page = 1,
    int limit = 10,
    required String token,
  }) {
    return _fetchPage(
      '/users/${Uri.encodeComponent(userId)}/projects',
      page: page,
      limit: limit,
      token: token,
    );
  }

  /// Creates a project owned by the authenticated user.
  ///
  /// The owner is derived by the backend from the JWT; no owner field is sent.
  Future<Project> createProject({
    required String name,
    required String description,
    required List<String> languages,
    required List<String> technologies,
    required ProjectStatus status,
    required String token,
  }) async {
    final response = await _client.post(
      '/projects',
      token: token,
      body: {
        'name': name,
        'description': description,
        'languages': languages,
        'technologies': technologies,
        'status': status.name,
      },
    );
    return _parseProject(response);
  }

  Future<PagedResult<Project>> _fetchPage(
    String path, {
    required int page,
    required int limit,
    String? token,
  }) async {
    final response = await _client.get(
      path,
      query: {'page': '$page', 'limit': '$limit'},
      token: token,
    );

    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de projetos inválida.',
      );
    }

    try {
      return PagedResult<Project>.fromJson(json, Project.fromJson);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de listagem de projetos inválida.',
        cause: error,
      );
    }
  }

  Project _parseProject(Object? response) {
    final json = _asJsonMap(response);
    if (json == null) {
      throw ApiException.invalidResponse('Resposta de projeto inválida.');
    }

    try {
      return Project.fromJson(json);
    } on DataParseException catch (error) {
      throw ApiException.invalidResponse(
        'Resposta de projeto inválida.',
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
