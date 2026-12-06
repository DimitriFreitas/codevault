import 'package:flutter_test/flutter_test.dart';

import 'package:codevault/services/token_store.dart';

void main() {
  group('InMemoryTokenStore', () {
    test('começa sem token', () {
      final store = InMemoryTokenStore();
      expect(store.token, isNull);
    });

    test('salva e recupera o token', () async {
      final store = InMemoryTokenStore();
      await store.save('token-123');
      expect(store.token, 'token-123');
    });

    test('sobrescreve o token anterior', () async {
      final store = InMemoryTokenStore();
      await store.save('primeiro');
      await store.save('segundo');
      expect(store.token, 'segundo');
    });

    test('limpa o token', () async {
      final store = InMemoryTokenStore();
      await store.save('token-123');
      await store.clear();
      expect(store.token, isNull);
    });

    test('ignora token vazio', () async {
      final store = InMemoryTokenStore();
      await store.save('   ');
      expect(store.token, isNull);
    });
  });
}
