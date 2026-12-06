import 'package:flutter_test/flutter_test.dart';

import 'package:codevault/config/app_config.dart';

void main() {
  group('AppConfig', () {
    test('usa as portas esperadas para cada serviço', () {
      expect(AppConfig.authPort, 5001);
      expect(AppConfig.projectPort, 5002);
      expect(AppConfig.commentPort, 5003);
      expect(AppConfig.favoritePort, 5005);
    });

    test('monta as URLs base a partir do host centralizado', () {
      final host = AppConfig.host;
      expect(host, isNotEmpty);
      expect(AppConfig.authBaseUrl, 'http://$host:5001');
      expect(AppConfig.projectBaseUrl, 'http://$host:5002');
      expect(AppConfig.commentBaseUrl, 'http://$host:5003');
      expect(AppConfig.favoriteBaseUrl, 'http://$host:5005');
    });
  });
}
