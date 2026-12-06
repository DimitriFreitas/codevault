import 'package:flutter/material.dart';

import '../models/comment.dart';
import '../services/api/api_exception.dart';
import '../state/app_scope.dart';
import '../state/app_state.dart';
import '../utils/auth_guard.dart';
import '../widgets/comment_tile.dart';
import '../widgets/empty_state.dart';
import '../widgets/project_status_chip.dart';
import '../widgets/tag_chips.dart';

/// Full project information plus the discussion thread.
///
/// Comments are readable by everyone; composing one requires authentication.
class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({super.key, required this.projectId});

  final String projectId;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  static const double _loadMoreThreshold = 320;

  final ScrollController _scrollController = ScrollController();
  String? _loadedProjectId;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedProjectId == widget.projectId) {
      return;
    }
    _loadedProjectId = widget.projectId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppScope.read(context).loadComments(widget.projectId);
      }
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final state = AppScope.read(context);
    final projectId = widget.projectId;
    if (state.isLoadingComments(projectId) ||
        !state.hasMoreComments(projectId) ||
        state.isLoadingMoreComments(projectId) ||
        state.commentsLoadMoreError(projectId) != null) {
      return;
    }
    if (_scrollController.position.extentAfter < _loadMoreThreshold) {
      state.loadMoreComments(projectId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final project = state.projectById(widget.projectId);

    if (project == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.search_off,
          title: 'Projeto não encontrado',
          message: 'Este projeto não está mais disponível no catálogo.',
        ),
      );
    }

    final comments = state.commentsFor(project.id);
    final isFavorite = state.isFavorite(project.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name),
        actions: [
          IconButton(
            key: const Key('detail_favorite'),
            tooltip: isFavorite
                ? 'Remover dos favoritos'
                : 'Adicionar aos favoritos',
            onPressed: () => _toggleFavorite(context, project.id),
            icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border),
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          Text(project.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Row(
            children: [
              ProjectStatusChip(status: project.status),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'por ${project.ownerName}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _SectionTitle('Descrição'),
          const SizedBox(height: 8),
          Text(
            project.description,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          _SectionTitle('Linguagens'),
          const SizedBox(height: 8),
          TagChips(tags: project.languages),
          const SizedBox(height: 24),
          _SectionTitle('Tecnologias'),
          const SizedBox(height: 8),
          TagChips(tags: project.technologies),
          const Divider(height: 48),
          _SectionTitle('Comentários (${comments.length})'),
          const SizedBox(height: 8),
          _buildComments(context, state, project.id, comments),
          const SizedBox(height: 16),
          _CommentComposer(projectId: project.id),
        ],
      ),
    );
  }

  Widget _buildComments(
    BuildContext context,
    AppState state,
    String projectId,
    List<Comment> comments,
  ) {
    final theme = Theme.of(context);
    final isLoading = state.isLoadingComments(projectId);
    final error = state.commentsError(projectId);

    if (isLoading && comments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            height: 24,
            width: 24,
            child: CircularProgressIndicator(
              key: Key('comments_loading'),
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    if (error != null && comments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error,
              key: const Key('comments_error'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('comments_retry'),
              onPressed: () => state.loadComments(projectId),
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }

    if (comments.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          'Nenhum comentário ainda. Seja o primeiro a comentar.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final comment in comments)
          CommentTile(
            authorName: comment.authorName,
            content: comment.content,
            createdAt: comment.createdAt,
          ),
        _buildCommentsFooter(theme, state, projectId),
      ],
    );
  }

  Widget _buildCommentsFooter(
    ThemeData theme,
    AppState state,
    String projectId,
  ) {
    if (state.isLoadingMoreComments(projectId)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            height: 24,
            width: 24,
            child: CircularProgressIndicator(
              key: Key('comments_load_more_loading'),
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    final error = state.commentsLoadMoreError(projectId);
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              error,
              key: const Key('comments_load_more_error'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('comments_load_more_retry'),
              onPressed: () => state.loadMoreComments(projectId),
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    );
  }
}

/// Comment form shown to authenticated users, or a login prompt otherwise.
class _CommentComposer extends StatefulWidget {
  const _CommentComposer({required this.projectId});

  final String projectId;

  @override
  State<_CommentComposer> createState() => _CommentComposerState();
}

class _CommentComposerState extends State<_CommentComposer> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await AppScope.read(context)
          .addComment(projectId: widget.projectId, content: _controller.text);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSubmitting = false;
        _errorMessage = _submissionErrorMessage(error);
      });
      return;
    }

    if (!mounted) {
      return;
    }

    _controller.clear();
    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Comentário publicado.')));
  }

  String _submissionErrorMessage(Object error) {
    if (error is ApiException) {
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
      }
    }
    return 'Não foi possível publicar o comentário.';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    if (!state.isAuthenticated) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Icon(Icons.lock_outline),
              const SizedBox(height: 8),
              const Text('Entre para comentar neste projeto.'),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('comment_login'),
                onPressed: () => ensureAuthenticated(
                  context,
                  reason: 'Entre para comentar.',
                ),
                child: const Text('Entrar'),
              ),
            ],
          ),
        ),
      );
    }

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TextFormField(
            key: const Key('comment_field'),
            controller: _controller,
            enabled: !_isSubmitting,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.newline,
            decoration: const InputDecoration(
              labelText: 'Escreva um comentário',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Digite um comentário.';
              }
              return null;
            },
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              key: const Key('comment_error'),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('comment_submit'),
            onPressed: _isSubmitting ? null : _submit,
            icon: _isSubmitting
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
            label: Text(_isSubmitting ? 'Publicando...' : 'Publicar'),
          ),
        ],
      ),
    );
  }
}
