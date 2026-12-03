import 'package:flutter/foundation.dart';

class ApiConfig {
  const ApiConfig._();

  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: kReleaseMode ? '' : 'http://127.0.0.1:8000',
  );

  static String get baseUrl {
    final configured = _configuredBaseUrl.trim();
    if (configured.isEmpty) {
      return '';
    }
    return configured.endsWith('/')
        ? configured.substring(0, configured.length - 1)
        : configured;
  }

  static bool get isConfigured => baseUrl.isNotEmpty;
}
