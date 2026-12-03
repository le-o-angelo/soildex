import 'package:flutter_test/flutter_test.dart';
import 'package:soildex/config/api_config.dart';

void main() {
  group('API base URL normalization', () {
    test('trims whitespace and repeated trailing slashes', () {
      expect(
        ApiConfig.normalizeBaseUrl('  http://127.0.0.1:8000////  '),
        'http://127.0.0.1:8000',
      );
    });

    test('removes unsupported API and auth suffixes', () {
      expect(
        ApiConfig.normalizeBaseUrl('https://soil.example.onrender.com/api/'),
        'https://soil.example.onrender.com',
      );
      expect(
        ApiConfig.normalizeBaseUrl(
          'https://soil.example.onrender.com/api/auth///',
        ),
        'https://soil.example.onrender.com',
      );
    });

    test('preserves custom reverse-proxy path prefixes', () {
      expect(
        ApiConfig.normalizeBaseUrl('https://gateway.example/soildex/'),
        'https://gateway.example/soildex',
      );
    });

    test('leaves an empty base URL unset', () {
      expect(ApiConfig.normalizeBaseUrl('  '), isEmpty);
    });

    test('rejects example hosts as unconfigured', () {
      expect(
        ApiConfig.isUsableBaseUrl('https://YOUR-FASTAPI-SERVICE.onrender.com'),
        isFalse,
      );
      expect(
        ApiConfig.isUsableBaseUrl('https://YOUR-RENDER-SERVICE.onrender.com'),
        isFalse,
      );
      expect(ApiConfig.isUsableBaseUrl('https://placeholder.example'), isFalse);
    });

    test('accepts local and production API origins', () {
      expect(ApiConfig.isUsableBaseUrl('http://127.0.0.1:8000'), isTrue);
      expect(
        ApiConfig.isUsableBaseUrl('https://soil-api.onrender.com'),
        isTrue,
      );
    });
  });
}
