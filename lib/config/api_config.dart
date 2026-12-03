import 'package:flutter/foundation.dart';

class ApiConfig {
  const ApiConfig._();

  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: kReleaseMode ? '' : 'http://127.0.0.1:8000',
  );

  static String get baseUrl => normalizeBaseUrl(_configuredBaseUrl);

  static String normalizeBaseUrl(String value) {
    final configured = value.trim();
    if (configured.isEmpty) {
      return '';
    }

    var withoutTrailingSlashes = configured;
    while (withoutTrailingSlashes.endsWith('/')) {
      withoutTrailingSlashes = withoutTrailingSlashes.substring(
        0,
        withoutTrailingSlashes.length - 1,
      );
    }

    final uri = Uri.tryParse(withoutTrailingSlashes);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      return withoutTrailingSlashes;
    }

    final pathSegments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    while (pathSegments.isNotEmpty &&
        const {'api', 'auth'}.contains(pathSegments.last.toLowerCase())) {
      pathSegments.removeLast();
    }

    var normalized = uri.replace(pathSegments: pathSegments).toString();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static bool get isConfigured => isUsableBaseUrl(baseUrl);

  static bool isUsableBaseUrl(String value) {
    final normalized = normalizeBaseUrl(value);
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return false;
    }

    final host = uri.host.toLowerCase();
    return !host.contains('your-fastapi-service') &&
        !host.contains('your-render-service') &&
        !host.contains('placeholder');
  }
}
