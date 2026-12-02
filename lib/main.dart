import 'package:flutter/material.dart';

import 'screens/auth_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/api_service.dart';
import 'theme/soil_theme.dart';

/// Starts SoilDex.
void main() {
  runApp(const SoilDexApp());
}

/// The root widget restores the saved login before showing the app.
class SoilDexApp extends StatefulWidget {
  const SoilDexApp({super.key});

  @override
  State<SoilDexApp> createState() => _SoilDexAppState();
}

class _SoilDexAppState extends State<SoilDexApp> {
  late Future<void> _sessionRestore;
  bool _restoreFailed = false;
  Object? _restoreError;

  @override
  void initState() {
    super.initState();
    _sessionRestore = _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      await ApiService.instance.restoreSession();
    } catch (error) {
      _restoreFailed = true;
      _restoreError = error;
    }
  }

  void _retryRestore() {
    setState(() {
      _restoreFailed = false;
      _restoreError = null;
      _sessionRestore = _restoreSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SoilDex',
      theme: buildSoilTheme(),
      home: FutureBuilder<void>(
        future: _sessionRestore,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (_restoreFailed) {
            return _SessionRestoreError(
              error: _restoreError,
              onRetry: _retryRestore,
            );
          }
          return ApiService.instance.currentUser == null
              ? const AuthScreen()
              : const DashboardScreen();
        },
      ),
    );
  }
}

class _SessionRestoreError extends StatelessWidget {
  const _SessionRestoreError({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Could not restore your session: $error'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
