import 'package:flutter/material.dart';

import '../models/project.dart';
import '../screens/project_detail_screen.dart';
import '../state/app_scope.dart';
import '../utils/auth_guard.dart';
import 'project_card.dart';

/// Scrollable list of [ProjectCard]s shared by the project list, my-projects
/// and favorites screens.
///
/// When [onLoadMore] is supplied, the list requests the next page as the user
/// approaches the bottom. The caller owns the pagination state ([hasMore],
/// [isLoadingMore] and [loadMoreError]).
class ProjectList extends StatefulWidget {
  const ProjectList({
    super.key,
    required this.projects,
    required this.emptyState,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.loadMoreError,
    this.onLoadMore,
  });

  final List<Project> projects;
  final Widget emptyState;
  final bool hasMore;
  final bool isLoadingMore;
  final String? loadMoreError;
  final VoidCallback? onLoadMore;

  @override
  State<ProjectList> createState() => _ProjectListState();
}

class _ProjectListState extends State<ProjectList> {
  static const double _loadMoreThreshold = 320;

  final ScrollController _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleScroll);
    _controller.dispose();
    super.dispose();
  }

  void _handleScroll() {
    final onLoadMore = widget.onLoadMore;
    if (onLoadMore == null) {
      return;
    }
    if (!widget.hasMore ||
        widget.isLoadingMore ||
        widget.loadMoreError != null) {
      return;
    }
    if (!_controller.hasClients) {
      return;
    }
    if (_controller.position.extentAfter < _loadMoreThreshold) {
      onLoadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.projects.isEmpty) {
      return widget.emptyState;
    }

    final showFooter =
        widget.isLoadingMore || widget.loadMoreError != null || widget.hasMore;

    return ListView.separated(
      controller: _controller,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: widget.projects.length + (showFooter ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index >= widget.projects.length) {
          return _buildFooter(context);
        }
        final project = widget.projects[index];
        return ProjectCard(
          project: project,
          ownerName: project.ownerName,
          isFavorite: AppScope.of(context).isFavorite(project.id),
          onToggleFavorite: () => _toggleFavorite(context, project.id),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ProjectDetailScreen(projectId: project.id),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);

    if (widget.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            height: 24,
            width: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final error = widget.loadMoreError;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error,
              key: const Key('load_more_error'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('load_more_retry'),
              onPressed: widget.onLoadMore,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }

    return const SizedBox(height: 24);
  }

  Future<void> _toggleFavorite(BuildContext context, String projectId) async {
    final authenticated = await ensureAuthenticated(
      context,
      reason: 'Entre para favoritar projetos.',
    );
    if (!authenticated || !context.mounted) {
      return;
    }
    AppScope.read(context).toggleFavorite(projectId);
  }
}
