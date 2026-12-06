import 'package:flutter_test/flutter_test.dart';

import 'package:codevault/models/auth_session.dart';
import 'package:codevault/models/model_parsing.dart';

void main() {
  group('AuthSession.fromJson', () {
    test('desserializa token e usuário', () {
      final session = AuthSession.fromJson({
        'token': 'jwt-token',
        'user': {'id': 'u1', 'name': 'Ana Souza', 'username': 'ana.souza'},
      });

      expect(session.token, 'jwt-token');
      expect(session.user.id, 'u1');
      expect(session.user.displayName, 'Ana Souza');
      expect(session.user.username, 'ana.souza');
    });

    test('lança DataParseException quando o token falta', () {
      expect(
        () => AuthSession.fromJson({
          'user': {'id': 'u1', 'name': 'Ana', 'username': 'ana'},
        }),
        throwsA(isA<DataParseException>()),
      );
    });

    test('lança DataParseException quando o usuário falta', () {
      expect(
        () => AuthSession.fromJson({'token': 'jwt-token'}),
        throwsA(isA<DataParseException>()),
      );
    });
  });
}
