import 'package:flutter/material.dart';

import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_drawer.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/login_required.dart';
import '../widgets/project_list.dart';

/// Projects favorited by the authenticated user, loaded directly from the
/// favorite-service. Gated behind login.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  String? _loadedForUserId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final userId = state.currentUser?.id;

    if (userId == null) {
      _loadedForUserId = null;
      return;
    }
    if (userId == _loadedForUserId) {
      return;
    }

    _loadedForUserId = userId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppScope.read(context).loadFavorites();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Favoritos')),
      drawer: const AppDrawer(),
      body: !state.isAuthenticated
          ? LoginRequiredView(
              message: 'Entre para ver os projetos que você favoritou.',
              onLogin: () => _login(context),
            )
          : _buildBody(state),
    );
  }

  Widget _buildBody(AppState state) {
    if (state.isLoadingFavorites && state.favoriteProjects.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(key: Key('favorites_loading')),
      );
    }

    final error = state.favoritesError;
    if (error != null && state.favoriteProjects.isEmpty) {
      return ErrorView(
        key: const Key('favorites_error'),
        message: error,
        onRetry: state.loadFavorites,
      );
    }

    return ProjectList(
      projects: state.favoriteProjects,
      hasMore: state.hasMoreFavorites,
      isLoadingMore: state.isLoadingMoreFavorites,
      loadMoreError: state.favoritesLoadMoreError,
      onLoadMore: state.loadMoreFavorites,
      emptyState: const EmptyState(
        icon: Icons.favorite_border,
        title: 'Você ainda não favoritou projetos',
        message: 'Toque no coração de um projeto para adicioná-lo aqui.',
      ),
    );
  }

  Future<void> _login(BuildContext context) async {
    await ensureAuthenticated(
      context,
      reason: 'Entre para ver seus favoritos.',
    );
  }
}
