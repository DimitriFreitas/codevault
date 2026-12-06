import 'package:flutter/material.dart';

import 'screens/favorites_screen.dart';
import 'screens/my_projects_screen.dart';
import 'screens/new_project_screen.dart';
import 'screens/project_list_screen.dart';
import 'services/api/auth_api.dart';
import 'services/api/comment_api.dart';
import 'services/api/favorite_api.dart';
import 'services/api/project_api.dart';
import 'services/project_repository.dart';
import 'services/token_store.dart';
import 'state/app_scope.dart';
import 'state/app_state.dart';
import 'widgets/error_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CodeVaultApp());
}

/// Root widget: wires the [AppState] into the tree and defines the routes.
class CodeVaultApp extends StatefulWidget {
  const CodeVaultApp({
    super.key,
    this.repository,
    this.authApi,
    this.projectApi,
    this.commentApi,
    this.favoriteApi,
    this.tokenStore,
  });

  /// Injectable data source for legacy seed data (used by tests).
  final ProjectRepository? repository;

  /// Injectable authentication API (used by tests).
  final AuthApi? authApi;

  /// Injectable project API (used by tests).
  final ProjectApi? projectApi;

  /// Injectable comment API (used by tests).
  final CommentApi? commentApi;

  /// Injectable favorite API (used by tests).
  final FavoriteApi? favoriteApi;

  /// Injectable token storage (used by tests).
  final TokenStore? tokenStore;

  @override
  State<CodeVaultApp> createState() => _CodeVaultAppState();
}

class _CodeVaultAppState extends State<CodeVaultApp> {
  late final AppState _state;

  @override
  void initState() {
    super.initState();
    _state = AppState(
      repository: widget.repository,
      authApi: widget.authApi,
      projectApi: widget.projectApi,
      commentApi: widget.commentApi,
      favoriteApi: widget.favoriteApi,
      tokenStore: widget.tokenStore,
    )..load();
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: _state,
      child: MaterialApp(
        title: 'CodeVault',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: .fromSeed(seedColor: const Color(0xFF3F51B5)),
        ),
        initialRoute: '/',
        routes: {
          '/': (_) => const _RootGate(),
          '/new-project': (_) => const NewProjectScreen(),
          '/my-projects': (_) => const MyProjectsScreen(),
          '/favorites': (_) => const FavoritesScreen(),
        },
      ),
    );
  }
}

/// Chooses what to show based on the data-loading status.
class _RootGate extends StatelessWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return switch (state.status) {
      AppStatus.loading => const _LoadingScreen(),
      AppStatus.error => Scaffold(
        body: SafeArea(
          child: ErrorView(
            message: state.errorMessage ?? 'Erro ao carregar os dados.',
            onRetry: state.load,
          ),
        ),
      ),
      AppStatus.ready => const ProjectListScreen(),
    };
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Carregando projetos...'),
          ],
        ),
      ),
    );
  }
}
