import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_user.dart';
import '../models/auth_session.dart';
import '../models/comment.dart';
import '../models/model_parsing.dart';
import '../models/project.dart';
import '../services/api/api_exception.dart';
import '../services/api/auth_api.dart';
import '../services/api/comment_api.dart';
import '../services/api/favorite_api.dart';
import '../services/api/project_api.dart';
import '../services/project_repository.dart';
import '../services/token_store.dart';

/// Loading lifecycle of the initial data.
enum AppStatus { loading, ready, error }

/// Holds the in-memory session, the paginated project data and the per-project
/// comment state for the app.
///
/// Projects, comments and favorites come from their respective backend
/// services. The static repository is still loaded for the legacy user data used
/// by features that have not been migrated yet.
class AppState extends ChangeNotifier {
  AppState({
    ProjectRepository? repository,
    AuthApi? authApi,
    ProjectApi? projectApi,
    CommentApi? commentApi,
    FavoriteApi? favoriteApi,
    TokenStore? tokenStore,
    this.projectsPageSize = 10,
    this.commentsPageSize = 10,
    this.favoritesPageSize = 10,
  }) : _repository = repository ?? const AssetProjectRepository(),
       _authApi = authApi ?? AuthApi(),
       _projectApi = projectApi ?? ProjectApi(),
       _commentApi = commentApi ?? CommentApi(),
       _favoriteApi = favoriteApi ?? FavoriteApi(),
       _tokenStore = tokenStore ?? InMemoryTokenStore();

  final ProjectRepository _repository;
  final AuthApi _authApi;
  final ProjectApi _projectApi;
  final CommentApi _commentApi;
  final FavoriteApi _favoriteApi;
  final TokenStore _tokenStore;

  /// Number of projects requested per page.
  final int projectsPageSize;

  /// Number of comments requested per page.
  final int commentsPageSize;

  /// Number of favorite projects requested per page.
  final int favoritesPageSize;

  AppStatus _status = AppStatus.loading;
  String? _errorMessage;
  List<AppUser> _users = const [];
  AppUser? _currentUser;
  String? _authError;

  /// IDs of the projects favorited by the authenticated user. Kept separately
  /// from [_favoriteProjects] so hearts stay consistent even before the
  /// favorites listing is opened.
  final Set<String> _favoriteIds = <String>{};
  List<Project> _favoriteProjects = const [];
  bool _hasMoreFavorites = false;
  int _nextFavoritesPage = 1;
  bool _isLoadingFavorites = false;
  bool _isLoadingMoreFavorites = false;
  String? _favoritesError;
  String? _favoritesLoadMoreError;
  String? _favoriteActionError;

  /// Bumped whenever the favorites state starts over (login/logout), so late
  /// responses from a previous session are discarded.
  int _favoritesSession = 0;

  /// Bumped when a fresh first page starts, discarding stale listing responses.
  int _favoritesGeneration = 0;

  /// Project IDs with a favorite operation currently in flight, mapped to the
  /// operation token so a late response cannot clear a newer operation.
  final Map<String, int> _favoriteOperations = <String, int>{};
  int _nextFavoriteOperation = 0;

  /// Comment listing state, kept independently for each project id.
  final Map<String, _ProjectCommentsState> _commentsByProject = {};

  List<Project> _projects = const [];
  bool _hasMoreProjects = false;
  int _nextProjectsPage = 1;
  bool _isLoadingInitialProjects = false;
  bool _isLoadingMoreProjects = false;
  String? _projectsLoadMoreError;

  List<Project> _myProjects = const [];
  bool _hasMoreMyProjects = false;
  int _nextMyProjectsPage = 1;
  bool _isLoadingMyProjects = false;
  bool _isLoadingMoreMyProjects = false;
  String? _myProjectsError;
  String? _myProjectsLoadMoreError;

  // Monotonic id used to discard results from superseded auth operations.
  int _nextAuthOperation = 0;
  int? _activeLoginOperation;

  AppStatus get status => _status;
  String? get errorMessage => _errorMessage;
  AppUser? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;

  /// Whether a login request is currently in flight.
  bool get isAuthenticating => _activeLoginOperation != null;

  /// Last authentication error, if any.
  String? get authError => _authError;

  /// Current JWT, or `null` when logged out.
  String? get authToken => _tokenStore.token;

  List<Project> get projects => List<Project>.unmodifiable(_projects);

  /// Whether the catalog has another page available.
  bool get hasMoreProjects => _hasMoreProjects;

  /// Whether an additional catalog page is being fetched.
  bool get isLoadingMoreProjects => _isLoadingMoreProjects;

  /// Error raised by the last attempt to load another catalog page.
  String? get projectsLoadMoreError => _projectsLoadMoreError;

  List<Project> get myProjects => List<Project>.unmodifiable(_myProjects);

  /// Whether the authenticated user's listing has another page available.
  bool get hasMoreMyProjects => _hasMoreMyProjects;

  /// Whether the first page of the authenticated user's projects is loading.
  bool get isLoadingMyProjects => _isLoadingMyProjects;

  /// Whether an additional page of the authenticated user's projects is loading.
  bool get isLoadingMoreMyProjects => _isLoadingMoreMyProjects;

  /// Error raised while loading the authenticated user's projects.
  String? get myProjectsError => _myProjectsError;

  /// Error raised by the last attempt to load more of the user's projects.
  String? get myProjectsLoadMoreError => _myProjectsLoadMoreError;

  /// Favorite projects loaded from the favorite-service, independent of the
  /// catalog listing.
  List<Project> get favoriteProjects =>
      List<Project>.unmodifiable(_favoriteProjects);

  /// Whether the favorites listing has another page available.
  bool get hasMoreFavorites => _hasMoreFavorites;

  /// Whether the first page of favorites is loading.
  bool get isLoadingFavorites => _isLoadingFavorites;

  /// Whether an additional favorites page is loading.
  bool get isLoadingMoreFavorites => _isLoadingMoreFavorites;

  /// Error raised while loading the first favorites page.
  String? get favoritesError => _favoritesError;

  /// Error raised by the last attempt to load more favorites.
  String? get favoritesLoadMoreError => _favoritesLoadMoreError;

  /// Error raised by the last favorite toggle operation.
  String? get favoriteActionError => _favoriteActionError;

  /// Whether a favorite operation is in flight for [projectId].
  bool isTogglingFavorite(String projectId) =>
      _favoriteOperations.containsKey(projectId);

  /// Loads the seed data and the first page of the public catalog.
  ///
  /// Safe to call again to retry after an error.
  Future<void> load() async {
    if (_isLoadingInitialProjects) {
      return;
    }
    _isLoadingInitialProjects = true;
    _status = AppStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final data = await _repository.load();
      _users = data.users;

      final result = await _projectApi.getProjects(
        page: 1,
        limit: projectsPageSize,
      );
      _projects = _uniqueProjects(result.items);
      _hasMoreProjects = result.hasMore;
      _nextProjectsPage = result.page + 1;
      _projectsLoadMoreError = null;
      _status = AppStatus.ready;
    } on ApiException catch (error) {
      _errorMessage = _projectErrorMessage(error);
      _status = AppStatus.error;
    } on DataParseException catch (error) {
      _errorMessage = error.message;
      _status = AppStatus.error;
    } catch (_) {
      _errorMessage = 'Ocorreu um erro inesperado ao carregar os dados.';
      _status = AppStatus.error;
    } finally {
      _isLoadingInitialProjects = false;
      notifyListeners();
    }
  }

  /// Loads the next catalog page, appending only projects not yet present.
  Future<void> loadMoreProjects() async {
    if (_isLoadingInitialProjects ||
        _isLoadingMoreProjects ||
        !_hasMoreProjects) {
      return;
    }

    final requestedPage = _nextProjectsPage;
    _isLoadingMoreProjects = true;
    _projectsLoadMoreError = null;
    notifyListeners();

    try {
      final result = await _projectApi.getProjects(
        page: requestedPage,
        limit: projectsPageSize,
      );
      _projects = _mergeProjects(_projects, result.items);
      _hasMoreProjects = result.hasMore;
      _nextProjectsPage = result.page + 1;
    } on ApiException catch (error) {
      _projectsLoadMoreError = _projectErrorMessage(
        error,
        fallback: 'Não foi possível carregar mais projetos.',
      );
    } on DataParseException catch (error) {
      _projectsLoadMoreError = error.message;
    } catch (_) {
      _projectsLoadMoreError = 'Não foi possível carregar mais projetos.';
    } finally {
      _isLoadingMoreProjects = false;
      notifyListeners();
    }
  }

  /// Loads the first page of the authenticated user's projects.
  Future<void> loadMyProjects() async {
    final user = _currentUser;
    final token = _tokenStore.token;
    if (user == null || token == null || token.isEmpty) {
      return;
    }
    if (_isLoadingMyProjects) {
      return;
    }

    _isLoadingMyProjects = true;
    _myProjectsError = null;
    _myProjectsLoadMoreError = null;
    notifyListeners();

    try {
      final result = await _projectApi.getUserProjects(
        user.id,
        page: 1,
        limit: projectsPageSize,
        token: token,
      );
      _myProjects = _uniqueProjects(result.items);
      _hasMoreMyProjects = result.hasMore;
      _nextMyProjectsPage = result.page + 1;
    } on ApiException catch (error) {
      _myProjectsError = _projectErrorMessage(
        error,
        fallback: 'Não foi possível carregar seus projetos.',
      );
    } on DataParseException catch (error) {
      _myProjectsError = error.message;
    } catch (_) {
      _myProjectsError = 'Não foi possível carregar seus projetos.';
    } finally {
      _isLoadingMyProjects = false;
      notifyListeners();
    }
  }

  /// Loads the next page of the authenticated user's projects.
  Future<void> loadMoreMyProjects() async {
    final user = _currentUser;
    final token = _tokenStore.token;
    if (user == null ||
        token == null ||
        token.isEmpty ||
        _isLoadingMyProjects ||
        _isLoadingMoreMyProjects ||
        !_hasMoreMyProjects) {
      return;
    }

    final requestedPage = _nextMyProjectsPage;
    _isLoadingMoreMyProjects = true;
    _myProjectsLoadMoreError = null;
    notifyListeners();

    try {
      final result = await _projectApi.getUserProjects(
        user.id,
        page: requestedPage,
        limit: projectsPageSize,
        token: token,
      );
      _myProjects = _mergeProjects(_myProjects, result.items);
      _hasMoreMyProjects = result.hasMore;
      _nextMyProjectsPage = result.page + 1;
    } on ApiException catch (error) {
      _myProjectsLoadMoreError = _projectErrorMessage(
        error,
        fallback: 'Não foi possível carregar mais projetos.',
      );
    } on DataParseException catch (error) {
      _myProjectsLoadMoreError = error.message;
    } catch (_) {
      _myProjectsLoadMoreError = 'Não foi possível carregar mais projetos.';
    } finally {
      _isLoadingMoreMyProjects = false;
      notifyListeners();
    }
  }

  /// Loads the first page of the authenticated user's favorites.
  ///
  /// Safe to call again to retry after an error.
  Future<void> loadFavorites() async {
    final user = _currentUser;
    final token = _tokenStore.token;
    if (user == null || token == null || token.isEmpty) {
      return;
    }
    if (_isLoadingFavorites || _isLoadingMoreFavorites) {
      return;
    }

    final userId = user.id;
    final session = _favoritesSession;
    final generation = ++_favoritesGeneration;
    _isLoadingFavorites = true;
    _favoritesError = null;
    _favoritesLoadMoreError = null;
    notifyListeners();

    try {
      final result = await _favoriteApi.getFavorites(
        userId,
        page: 1,
        limit: favoritesPageSize,
        token: token,
      );
      if (session != _favoritesSession ||
          generation != _favoritesGeneration ||
          _currentUser?.id != userId) {
        return;
      }
      _favoriteProjects = _uniqueProjects(result.items);
      _favoriteIds.addAll(result.items.map((project) => project.id));
      _hasMoreFavorites = result.hasMore;
      _nextFavoritesPage = result.page + 1;
    } on ApiException catch (error) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesError = _favoriteErrorMessage(
          error,
          fallback: 'Não foi possível carregar seus favoritos.',
        );
      }
    } on DataParseException catch (error) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesError = error.message;
      }
    } catch (_) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesError = 'Não foi possível carregar seus favoritos.';
      }
    } finally {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _isLoadingFavorites = false;
        notifyListeners();
      }
    }
  }

  /// Loads the next favorites page, appending only unseen projects.
  Future<void> loadMoreFavorites() async {
    final user = _currentUser;
    final token = _tokenStore.token;
    if (user == null ||
        token == null ||
        token.isEmpty ||
        _isLoadingFavorites ||
        _isLoadingMoreFavorites ||
        !_hasMoreFavorites) {
      return;
    }

    final userId = user.id;
    final session = _favoritesSession;
    final generation = _favoritesGeneration;
    final requestedPage = _nextFavoritesPage;
    _isLoadingMoreFavorites = true;
    _favoritesLoadMoreError = null;
    notifyListeners();

    try {
      final result = await _favoriteApi.getFavorites(
        userId,
        page: requestedPage,
        limit: favoritesPageSize,
        token: token,
      );
      if (session != _favoritesSession ||
          generation != _favoritesGeneration ||
          _currentUser?.id != userId) {
        return;
      }
      _favoriteProjects = _mergeProjects(_favoriteProjects, result.items);
      _favoriteIds.addAll(result.items.map((project) => project.id));
      _hasMoreFavorites = result.hasMore;
      _nextFavoritesPage = result.page + 1;
    } on ApiException catch (error) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesLoadMoreError = _favoriteErrorMessage(
          error,
          fallback: 'Não foi possível carregar mais favoritos.',
        );
      }
    } on DataParseException catch (error) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesLoadMoreError = error.message;
      }
    } catch (_) {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _favoritesLoadMoreError = 'Não foi possível carregar mais favoritos.';
      }
    } finally {
      if (session == _favoritesSession && generation == _favoritesGeneration) {
        _isLoadingMoreFavorites = false;
        notifyListeners();
      }
    }
  }

  /// Attempts to log in against the auth-service. Returns `true` on success.
  ///
  /// Concurrent calls are rejected: while a login is in flight this returns
  /// `false` without issuing another request. Results from a login that was
  /// superseded by a logout are discarded so the state never becomes
  /// inconsistent.
  Future<bool> login(String username, String password) async {
    if (_activeLoginOperation != null) {
      return false;
    }

    final operation = ++_nextAuthOperation;
    _activeLoginOperation = operation;
    _authError = null;
    notifyListeners();

    AuthSession? session;
    ApiException? failure;
    try {
      session = await _authApi.login(username.trim(), password);
    } on ApiException catch (error) {
      failure = error;
    } on DataParseException catch (error) {
      failure = ApiException.invalidResponse(
        'Resposta de autenticação inválida.',
        cause: error,
      );
    } catch (error) {
      failure = ApiException.network(
        'Não foi possível concluir o login.',
        cause: error,
      );
    }

    // A logout (or a newer operation) superseded this login while it awaited.
    if (_activeLoginOperation != operation) {
      return false;
    }

    if (session != null) {
      await _tokenStore.save(session.token);

      // Logout may have happened while the token was being saved.
      if (_activeLoginOperation != operation) {
        await _tokenStore.clear();
        return false;
      }

      _currentUser = session.user;
      _authError = null;
      _activeLoginOperation = null;
      _resetFavorites();
      notifyListeners();

      // Favorites must never block or invalidate the login; failures are kept
      // in the favorites state for the screen to expose.
      unawaited(loadFavorites());
      return true;
    }

    _authError = _authErrorMessage(failure!);
    _activeLoginOperation = null;
    notifyListeners();
    return false;
  }

  /// Ends the session.
  ///
  /// Local state and the stored token are cleared immediately and
  /// unconditionally; the backend logout is attempted afterwards and its
  /// failure is ignored.
  Future<void> logout() async {
    final token = _tokenStore.token;

    _nextAuthOperation++;
    _activeLoginOperation = null;
    _currentUser = null;
    _authError = null;
    _resetMyProjects();
    _resetFavorites();
    notifyListeners();

    await _tokenStore.clear();

    if (token == null || token.isEmpty) {
      return;
    }

    try {
      await _authApi.logout(token);
    } catch (_) {
      // Logout is best-effort: the local session is already gone.
    }
  }

  String _authErrorMessage(ApiException error) {
    switch (error.type) {
      case ApiErrorType.network:
        return 'Não foi possível conectar ao servidor.';
      case ApiErrorType.timeout:
        return 'A conexão excedeu o tempo limite. Tente novamente.';
      case ApiErrorType.invalidResponse:
        return 'Resposta inválida do servidor.';
      case ApiErrorType.http:
        if (error.statusCode == 401) {
          return 'Usuário ou senha inválidos.';
        }
        if (error.statusCode == 503) {
          return 'Serviço indisponível no momento. Tente novamente mais tarde.';
        }
        if (error.statusCode != null && error.statusCode! >= 500) {
          return 'Erro no servidor. Tente novamente mais tarde.';
        }
        final backendMessage = error.backendMessage;
        if (backendMessage != null && backendMessage.isNotEmpty) {
          return backendMessage;
        }
        return 'Não foi possível entrar.';
    }
  }

  String _projectErrorMessage(
    ApiException error, {
    String fallback = 'Não foi possível carregar os projetos.',
  }) {
    switch (error.type) {
      case ApiErrorType.network:
        return 'Não foi possível conectar ao servidor.';
      case ApiErrorType.timeout:
        return 'A conexão excedeu o tempo limite. Tente novamente.';
      case ApiErrorType.invalidResponse:
        return 'Resposta inválida do servidor.';
      case ApiErrorType.http:
        if (error.statusCode == 401) {
          return 'Sua sessão expirou. Entre novamente.';
        }
        if (error.statusCode == 404) {
          return error.backendMessage ?? 'Recurso não encontrado.';
        }
        if (error.statusCode == 503) {
          return 'Serviço indisponível no momento. Tente novamente mais tarde.';
        }
        if (error.statusCode != null && error.statusCode! >= 500) {
          return 'Erro no servidor. Tente novamente mais tarde.';
        }
        final backendMessage = error.backendMessage;
        if (backendMessage != null && backendMessage.isNotEmpty) {
          return backendMessage;
        }
        return fallback;
    }
  }

  String _commentErrorMessage(
    ApiException error, {
    String fallback = 'Não foi possível carregar os comentários.',
  }) {
    switch (error.type) {
      case ApiErrorType.network:
        return 'Não foi possível conectar ao servidor.';
      case ApiErrorType.timeout:
        return 'A conexão excedeu o tempo limite. Tente novamente.';
      case ApiErrorType.invalidResponse:
        return 'Resposta inválida do servidor.';
      case ApiErrorType.http:
        if (error.statusCode == 401) {
          return 'Sua sessão expirou. Entre novamente.';
        }
        if (error.statusCode == 403) {
          return error.backendMessage ?? 'Acesso negado.';
        }
        if (error.statusCode == 404) {
          return error.backendMessage ?? 'Projeto não encontrado.';
        }
        if (error.statusCode == 503) {
          return 'Serviço indisponível no momento. Tente novamente mais tarde.';
        }
        if (error.statusCode != null && error.statusCode! >= 500) {
          return 'Erro no servidor. Tente novamente mais tarde.';
        }
        final backendMessage = error.backendMessage;
        if (backendMessage != null && backendMessage.isNotEmpty) {
          return backendMessage;
        }
        return fallback;
    }
  }

  String _favoriteErrorMessage(
    ApiException error, {
    String fallback = 'Não foi possível atualizar os favoritos.',
  }) {
    switch (error.type) {
      case ApiErrorType.network:
        return 'Não foi possível conectar ao servidor.';
      case ApiErrorType.timeout:
        return 'A conexão excedeu o tempo limite. Tente novamente.';
      case ApiErrorType.invalidResponse:
        return 'Resposta inválida do servidor.';
      case ApiErrorType.http:
        if (error.statusCode == 401) {
          return 'Sua sessão expirou. Entre novamente.';
        }
        if (error.statusCode == 403) {
          return error.backendMessage ?? 'Acesso negado.';
        }
        if (error.statusCode == 404) {
          return error.backendMessage ?? 'Projeto não encontrado.';
        }
        if (error.statusCode == 503) {
          return 'Serviço indisponível no momento. Tente novamente mais tarde.';
        }
        if (error.statusCode != null && error.statusCode! >= 500) {
          return 'Erro no servidor. Tente novamente mais tarde.';
        }
        final backendMessage = error.backendMessage;
        if (backendMessage != null && backendMessage.isNotEmpty) {
          return backendMessage;
        }
        return fallback;
    }
  }

  _ProjectCommentsState _commentsState(String projectId) {
    return _commentsByProject.putIfAbsent(
      projectId,
      () => _ProjectCommentsState(),
    );
  }

  List<Comment> _uniqueComments(Iterable<Comment> comments) {
    final seen = <String>{};
    final unique = <Comment>[];
    for (final comment in comments) {
      if (seen.add(comment.id)) {
        unique.add(comment);
      }
    }
    return List<Comment>.unmodifiable(unique);
  }

  List<Comment> _mergeComments(
    List<Comment> current,
    Iterable<Comment> incoming,
  ) {
    final byId = <String, Comment>{
      for (final comment in current) comment.id: comment,
    };
    for (final comment in incoming) {
      byId.putIfAbsent(comment.id, () => comment);
    }
    return List<Comment>.unmodifiable(byId.values);
  }

  Future<Project> addProject({
    required String name,
    required String description,
    required List<String> languages,
    required List<String> technologies,
    required ProjectStatus status,
  }) async {
    final owner = _currentUser;
    final token = _tokenStore.token;
    if (owner == null || token == null || token.isEmpty) {
      throw StateError('É necessário entrar para cadastrar projetos.');
    }

    final project = await _projectApi.createProject(
      name: name.trim(),
      description: description.trim(),
      languages: languages,
      technologies: technologies,
      status: status,
      token: token,
    );

    _projects = _mergeProjects(_projects, [project]);
    _myProjects = _mergeProjects(_myProjects, [project]);
    notifyListeners();
    return project;
  }

  bool isFavorite(String projectId) => _favoriteIds.contains(projectId);

  /// Toggles [projectId] as a favorite through the favorite-service.
  ///
  /// Concurrent operations for the same project are ignored. The local state is
  /// only changed after the backend confirms success, so failures never leave a
  /// heart out of sync. A `404` on removal is treated as the desired end state.
  Future<void> toggleFavorite(String projectId) async {
    final user = _currentUser;
    final token = _tokenStore.token;
    if (user == null || token == null || token.isEmpty) {
      return;
    }
    if (_favoriteOperations.containsKey(projectId)) {
      return;
    }
    final operation = ++_nextFavoriteOperation;
    _favoriteOperations[projectId] = operation;

    final userId = user.id;
    final session = _favoritesSession;
    final wasFavorite = _favoriteIds.contains(projectId);
    _favoriteActionError = null;

    try {
      if (wasFavorite) {
        try {
          await _favoriteApi.removeFavorite(projectId, token: token);
        } on ApiException catch (error) {
          if (error.statusCode != 404) {
            rethrow;
          }
        }
      } else {
        await _favoriteApi.addFavorite(projectId, token: token);
      }

      if (_currentUser?.id != userId || session != _favoritesSession) {
        return;
      }

      if (wasFavorite) {
        _favoriteIds.remove(projectId);
        _favoriteProjects = _favoriteProjects
            .where((project) => project.id != projectId)
            .toList(growable: false);
      } else {
        _favoriteIds.add(projectId);
      }
      notifyListeners();
    } on ApiException catch (error) {
      if (_currentUser?.id == userId && session == _favoritesSession) {
        _favoriteActionError = _favoriteErrorMessage(error);
        notifyListeners();
      }
    } on DataParseException catch (error) {
      if (_currentUser?.id == userId && session == _favoritesSession) {
        _favoriteActionError = error.message;
        notifyListeners();
      }
    } catch (_) {
      if (_currentUser?.id == userId && session == _favoritesSession) {
        _favoriteActionError = 'Não foi possível atualizar os favoritos.';
        notifyListeners();
      }
    } finally {
      if (_favoriteOperations[projectId] == operation) {
        _favoriteOperations.remove(projectId);
      }
    }
  }

  /// Comments currently loaded for [projectId], ordered by creation time.
  List<Comment> commentsFor(String projectId) {
    final comments = _commentsByProject[projectId]?.comments;
    if (comments == null || comments.isEmpty) {
      return const [];
    }
    return List<Comment>.unmodifiable(comments);
  }

  /// Whether the first page of comments for [projectId] is loading.
  bool isLoadingComments(String projectId) =>
      _commentsByProject[projectId]?.isLoading ?? false;

  /// Whether [projectId] has another comments page available.
  bool hasMoreComments(String projectId) =>
      _commentsByProject[projectId]?.hasMore ?? false;

  /// Whether an additional comments page for [projectId] is loading.
  bool isLoadingMoreComments(String projectId) =>
      _commentsByProject[projectId]?.isLoadingMore ?? false;

  /// Error raised while loading the first comments page for [projectId].
  String? commentsError(String projectId) =>
      _commentsByProject[projectId]?.error;

  /// Error raised by the last attempt to load more comments for [projectId].
  String? commentsLoadMoreError(String projectId) =>
      _commentsByProject[projectId]?.loadMoreError;

  /// Loads (or reloads) the first page of comments for [projectId].
  Future<void> loadComments(String projectId) async {
    final current = _commentsState(projectId);
    if (current.isLoading || current.isLoadingMore) {
      return;
    }

    final generation = ++current.generation;
    current.isLoading = true;
    current.error = null;
    current.loadMoreError = null;
    notifyListeners();

    try {
      final result = await _commentApi.getComments(
        projectId,
        page: 1,
        limit: commentsPageSize,
      );
      if (generation != current.generation) {
        return;
      }
      current.comments = _uniqueComments(result.items);
      current.hasMore = result.hasMore;
      current.nextPage = result.page + 1;
    } on ApiException catch (error) {
      if (generation == current.generation) {
        current.error = _commentErrorMessage(error);
      }
    } on DataParseException catch (error) {
      if (generation == current.generation) {
        current.error = error.message;
      }
    } catch (_) {
      if (generation == current.generation) {
        current.error = 'Não foi possível carregar os comentários.';
      }
    } finally {
      if (generation == current.generation) {
        current.isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Loads the next comments page for [projectId], appending unseen comments.
  Future<void> loadMoreComments(String projectId) async {
    final current = _commentsState(projectId);
    if (current.isLoading || current.isLoadingMore || !current.hasMore) {
      return;
    }

    final requestedPage = current.nextPage;
    final generation = current.generation;
    current.isLoadingMore = true;
    current.loadMoreError = null;
    notifyListeners();

    try {
      final result = await _commentApi.getComments(
        projectId,
        page: requestedPage,
        limit: commentsPageSize,
      );
      if (generation != current.generation) {
        return;
      }
      current.comments = _mergeComments(current.comments, result.items);
      current.hasMore = result.hasMore;
      current.nextPage = result.page + 1;
    } on ApiException catch (error) {
      if (generation == current.generation) {
        current.loadMoreError = _commentErrorMessage(
          error,
          fallback: 'Não foi possível carregar mais comentários.',
        );
      }
    } on DataParseException catch (error) {
      if (generation == current.generation) {
        current.loadMoreError = error.message;
      }
    } catch (_) {
      if (generation == current.generation) {
        current.loadMoreError = 'Não foi possível carregar mais comentários.';
      }
    } finally {
      if (generation == current.generation) {
        current.isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  /// Publishes a comment authored by the current user through the API.
  ///
  /// Throws [StateError] when logged out and rethrows [ApiException] on
  /// backend failures without mutating the local list.
  Future<Comment> addComment({
    required String projectId,
    required String content,
  }) async {
    final author = _currentUser;
    final token = _tokenStore.token;
    if (author == null || token == null || token.isEmpty) {
      throw StateError('É necessário entrar para comentar.');
    }

    final comment = await _commentApi.createComment(
      projectId,
      content: content.trim(),
      token: token,
    );

    final current = _commentsState(projectId);
    current.comments = _mergeComments(current.comments, [comment]);
    notifyListeners();
    return comment;
  }

  Project? projectById(String id) {
    for (final project in _projects) {
      if (project.id == id) {
        return project;
      }
    }
    for (final project in _myProjects) {
      if (project.id == id) {
        return project;
      }
    }
    for (final project in _favoriteProjects) {
      if (project.id == id) {
        return project;
      }
    }
    return null;
  }

  AppUser? userById(String id) {
    for (final user in _users) {
      if (user.id == id) {
        return user;
      }
    }
    return null;
  }

  String ownerName(String ownerId) =>
      userById(ownerId)?.displayName ?? 'Usuário desconhecido';

  List<Project> _uniqueProjects(Iterable<Project> projects) {
    final seen = <String>{};
    final unique = <Project>[];
    for (final project in projects) {
      if (seen.add(project.id)) {
        unique.add(project);
      }
    }
    return List<Project>.unmodifiable(unique);
  }

  List<Project> _mergeProjects(
    List<Project> current,
    Iterable<Project> incoming,
  ) {
    final byId = <String, Project>{
      for (final project in current) project.id: project,
    };
    for (final project in incoming) {
      byId.putIfAbsent(project.id, () => project);
    }
    return List<Project>.unmodifiable(byId.values);
  }

  void _resetMyProjects() {
    _myProjects = const [];
    _hasMoreMyProjects = false;
    _nextMyProjectsPage = 1;
    _isLoadingMyProjects = false;
    _isLoadingMoreMyProjects = false;
    _myProjectsError = null;
    _myProjectsLoadMoreError = null;
  }

  void _resetFavorites() {
    _favoritesSession++;
    _favoritesGeneration++;
    _favoriteIds.clear();
    _favoriteProjects = const [];
    _hasMoreFavorites = false;
    _nextFavoritesPage = 1;
    _isLoadingFavorites = false;
    _isLoadingMoreFavorites = false;
    _favoritesError = null;
    _favoritesLoadMoreError = null;
    _favoriteActionError = null;
    _favoriteOperations.clear();
  }
}

/// Mutable comment listing state for a single project.
///
/// Each project keeps its own pagination cursor and loading/error flags so
/// navigating between project details never mixes their state.
class _ProjectCommentsState {
  List<Comment> comments = const [];
  bool hasMore = false;
  int nextPage = 1;
  bool isLoading = false;
  bool isLoadingMore = false;
  String? error;
  String? loadMoreError;

  /// Bumped when a fresh first page starts, so stale responses are discarded.
  int generation = 0;
}
