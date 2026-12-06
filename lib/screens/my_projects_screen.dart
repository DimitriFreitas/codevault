import 'package:flutter/material.dart';

import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../utils/auth_guard.dart';
import '../widgets/app_drawer.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/login_required.dart';
import '../widgets/project_list.dart';

/// Projects owned by the authenticated user. Gated behind login.
class MyProjectsScreen extends StatefulWidget {
  const MyProjectsScreen({super.key});

  @override
  State<MyProjectsScreen> createState() => _MyProjectsScreenState();
}

class _MyProjectsScreenState extends State<MyProjectsScreen> {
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
        AppScope.read(context).loadMyProjects();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Meus projetos')),
      drawer: const AppDrawer(),
      body: !state.isAuthenticated
          ? LoginRequiredView(
              message: 'Entre para ver os projetos que você cadastrou.',
              onLogin: () => _login(context),
            )
          : _buildBody(state),
    );
  }

  Widget _buildBody(AppState state) {
    if (state.isLoadingMyProjects && state.myProjects.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final error = state.myProjectsError;
    if (error != null && state.myProjects.isEmpty) {
      return ErrorView(message: error, onRetry: state.loadMyProjects);
    }

    return ProjectList(
      projects: state.myProjects,
      hasMore: state.hasMoreMyProjects,
      isLoadingMore: state.isLoadingMoreMyProjects,
      loadMoreError: state.myProjectsLoadMoreError,
      onLoadMore: state.loadMoreMyProjects,
      emptyState: const EmptyState(
        icon: Icons.create_new_folder_outlined,
        title: 'Você ainda não cadastrou projetos',
        message: 'Use o botão "Novo projeto" no catálogo para começar.',
      ),
    );
  }

  Future<void> _login(BuildContext context) async {
    await ensureAuthenticated(context, reason: 'Entre para ver seus projetos.');
  }
}
