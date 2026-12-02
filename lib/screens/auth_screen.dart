import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'dashboard_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.initialRegister = false});

  final bool initialRegister;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  late bool _isRegistering;
  bool _isSubmitting = false;
  String? _error;
  bool _validationError = false;

  @override
  void initState() {
    super.initState();
    _isRegistering = widget.initialRegister;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    try {
      final username = _usernameController.text.trim();
      if (_isRegistering) {
        await ApiService.instance.register(
          username: username,
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
      } else {
        await ApiService.instance.login(
          username: username,
          password: _passwordController.text,
        );
      }

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: Colors.green.shade800,
            content: Text(
              _isRegistering
                  ? 'Account created successfully'
                  : 'Signed in successfully',
            ),
          ),
        );
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (context) => const DashboardScreen()),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      final message = error is ApiException ? error.message : error.toString();
      setState(() {
        _error = message;
        _validationError =
            error is ApiException &&
            (error.statusCode == 400 || error.statusCode == 422);
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SoilDex')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Icon(
                  Icons.grass,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  _isRegistering
                      ? 'Create your SoilDex account'
                      : 'Welcome to SoilDex',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  _isRegistering
                      ? 'Sign up to keep your soil insights close at hand.'
                      : 'Sign in to continue to your soil dashboard.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color:
                          (_validationError
                                  ? Colors.orange.shade100
                                  : Colors.red.shade100)
                              .withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _validationError
                              ? Icons.warning_amber_outlined
                              : Icons.error_outline,
                          color: _validationError
                              ? Colors.orange.shade900
                              : Colors.red.shade800,
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_error!)),
                        TextButton(
                          onPressed: _isSubmitting ? null : _submit,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                TextFormField(
                  controller: _usernameController,
                  textInputAction: _isRegistering
                      ? TextInputAction.next
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: _isRegistering
                        ? 'Username'
                        : 'Username or email',
                    prefixIcon: const Icon(Icons.person_outline),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return _isRegistering
                          ? 'Enter a username.'
                          : 'Enter your username or email.';
                    }
                    if (_isRegistering && value.trim().length < 3) {
                      return 'Username must be at least 3 characters.';
                    }
                    return null;
                  },
                ),
                if (_isRegistering) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty || !email.contains('@')) {
                        return 'Enter a valid email address.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  onFieldSubmitted: (_) => _submit(),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Enter your password.';
                    }
                    if (_isRegistering && value.length < 8) {
                      return 'Password must be at least 8 characters.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_isRegistering ? 'Create Account' : 'Sign In'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => setState(() {
                          _isRegistering = !_isRegistering;
                          _error = null;
                        }),
                  child: Text(
                    _isRegistering
                        ? 'Already have an account? Sign in'
                        : 'New to SoilDex? Create an account',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
