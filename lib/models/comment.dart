import 'model_parsing.dart';

/// A comment written by a user on a project.
class Comment {
  const Comment({
    required this.id,
    required this.projectId,
    required this.authorId,
    required this.authorName,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final String projectId;
  final String authorId;

  /// Display name of the author, as returned by the comment-service.
  final String authorName;
  final String content;
  final DateTime createdAt;

  factory Comment.fromJson(Map<String, dynamic> json) {
    return Comment(
      id: requireString(json, 'id'),
      projectId: requireString(json, 'projectId'),
      authorId: requireString(json, 'authorId'),
      authorName: requireString(json, 'authorName'),
      content: requireString(json, 'content'),
      createdAt: requireDateTime(json, 'createdAt'),
    );
  }
}
