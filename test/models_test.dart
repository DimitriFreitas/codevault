import 'package:flutter_test/flutter_test.dart';

import 'package:codevault/models/comment.dart';
import 'package:codevault/models/model_parsing.dart';
import 'package:codevault/models/project.dart';
import 'package:codevault/services/project_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Project.fromJson', () {
    test('lê todos os campos', () {
      final project = Project.fromJson({
        'id': 'p1',
        'name': 'Projeto',
        'description': 'Descrição',
        'languages': ['Dart', 'C'],
        'technologies': ['Flutter'],
        'status': 'completed',
        'ownerId': 'u1',
        'ownerName': 'Ana Souza',
      });

      expect(project.id, 'p1');
      expect(project.name, 'Projeto');
      expect(project.description, 'Descrição');
      expect(project.languages, ['Dart', 'C']);
      expect(project.technologies, ['Flutter']);
      expect(project.status, ProjectStatus.completed);
      expect(project.ownerId, 'u1');
      expect(project.ownerName, 'Ana Souza');
    });

    test('lança exceção para status desconhecido', () {
      expect(
        () => Project.fromJson({
          'id': 'p1',
          'name': 'Projeto',
          'description': 'Descrição',
          'languages': ['Dart'],
          'technologies': ['Flutter'],
          'status': 'inexistente',
          'ownerId': 'u1',
          'ownerName': 'Ana Souza',
        }),
        throwsA(isA<DataParseException>()),
      );
    });

    test('lança exceção quando um campo obrigatório falta', () {
      expect(
        () => Project.fromJson({
          'id': 'p1',
          'name': '',
          'description': 'Descrição',
          'languages': ['Dart'],
          'technologies': ['Flutter'],
          'status': 'planning',
          'ownerId': 'u1',
          'ownerName': 'Ana Souza',
        }),
        throwsA(isA<DataParseException>()),
      );
    });

    test('lança exceção quando ownerName falta', () {
      expect(
        () => Project.fromJson({
          'id': 'p1',
          'name': 'Projeto',
          'description': 'Descrição',
          'languages': ['Dart'],
          'technologies': ['Flutter'],
          'status': 'planning',
          'ownerId': 'u1',
        }),
        throwsA(isA<DataParseException>()),
      );
    });
  });

  group('Comment.fromJson', () {
    test('lê authorName e interpreta createdAt em ISO-8601', () {
      final comment = Comment.fromJson({
        'id': 'c1',
        'projectId': 'p1',
        'authorId': 'u2',
        'authorName': 'Bruno Lima',
        'content': 'Ótimo projeto!',
        'createdAt': '2026-09-02T14:30:00Z',
      });

      expect(comment.id, 'c1');
      expect(comment.projectId, 'p1');
      expect(comment.authorId, 'u2');
      expect(comment.authorName, 'Bruno Lima');
      expect(comment.content, 'Ótimo projeto!');
      expect(comment.createdAt, DateTime.utc(2026, 9, 2, 14, 30));
    });

    test('lança exceção quando authorName falta', () {
      expect(
        () => Comment.fromJson({
          'id': 'c1',
          'projectId': 'p1',
          'authorId': 'u2',
          'content': 'Ótimo projeto!',
          'createdAt': '2026-09-02T14:30:00Z',
        }),
        throwsA(isA<DataParseException>()),
      );
    });
  });

  group('AssetProjectRepository', () {
    test('carrega e desserializa os assets JSON empacotados', () async {
      final data = await const AssetProjectRepository().load();

      expect(data.users, isNotEmpty);
      expect(data.projects, isNotEmpty);
      expect(data.comments, isNotEmpty);
    });
  });
}
