import 'package:flutter_test/flutter_test.dart';

import 'package:codevault/models/model_parsing.dart';
import 'package:codevault/models/paged_result.dart';

void main() {
  group('PagedResult.fromJson', () {
    test('desserializa itens de forma genérica e os metadados', () {
      final result = PagedResult<String>.fromJson({
        'items': [
          {'id': 'p1'},
          {'id': 'p2'},
        ],
        'page': 2,
        'limit': 2,
        'total': 5,
        'hasMore': true,
      }, (json) => json['id'] as String);

      expect(result.items, ['p1', 'p2']);
      expect(result.page, 2);
      expect(result.limit, 2);
      expect(result.total, 5);
      expect(result.hasMore, isTrue);
    });

    test('aceita números decodificados como num', () {
      final result = PagedResult<int>.fromJson({
        'items': [
          {'value': 1},
        ],
        'page': 1.0,
        'limit': 10.0,
        'total': 1.0,
        'hasMore': false,
      }, (json) => json['value'] as int);

      expect(result.items, [1]);
      expect(result.page, 1);
      expect(result.limit, 10);
      expect(result.total, 1);
      expect(result.hasMore, isFalse);
    });

    test('funciona com lista vazia', () {
      final result = PagedResult<String>.fromJson({
        'items': <Object>[],
        'page': 1,
        'limit': 10,
        'total': 0,
        'hasMore': false,
      }, (json) => json['id'] as String);

      expect(result.items, isEmpty);
      expect(result.total, 0);
    });

    test('lança DataParseException quando items está ausente', () {
      expect(
        () => PagedResult<String>.fromJson({
          'page': 1,
          'limit': 10,
          'total': 0,
          'hasMore': false,
        }, (json) => json['id'] as String),
        throwsA(isA<DataParseException>()),
      );
    });

    test('lança DataParseException quando hasMore é inválido', () {
      expect(
        () => PagedResult<String>.fromJson({
          'items': <Object>[],
          'page': 1,
          'limit': 10,
          'total': 0,
          'hasMore': 'não',
        }, (json) => json['id'] as String),
        throwsA(isA<DataParseException>()),
      );
    });
  });
}
