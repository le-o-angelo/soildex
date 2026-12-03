import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'dashboard_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.initialRegister = false,
    this.initialMessage,
  });

  final bool initialRegister;
  final String? initialMessage;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  late bool _isRegistering;
  bool _isSubmitting = false;
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  String? _error;
  bool _validationError = false;

  @override
  void initState() {
    super.initState();
    _isRegistering = widget.initialRegister;
    if (widget.initialMessage != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(widget.initialMessage!)));
        }
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  List<MapEntry<String, bool>> get _passwordRequirements {
    final password = _passwordController.text;
    return [
      MapEntry('At least 8 characters', password.length >= 8),
      MapEntry(
        'At least 1 uppercase letter',
        RegExp(r'[A-Z]').hasMatch(password),
      ),
      MapEntry(
        'At least 1 lowercase letter',
        RegExp(r'[a-z]').hasMatch(password),
      ),
      MapEntry('At least 1 number', RegExp(r'[0-9]').hasMatch(password)),
      MapEntry(
        'At least 1 special character',
        RegExp(r'[^A-Za-z0-9]').hasMatch(password),
      ),
    ];
  }

  String? _passwordValidationMessage(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password.';
    if (utf8.encode(value).length > 72) {
      return 'Password cannot exceed 72 UTF-8 bytes.';
    }
    final missing = _passwordRequirements
        .where((requirement) => !requirement.value)
        .map((requirement) => requirement.key.toLowerCase())
        .toList();
    return missing.isEmpty
        ? null
        : 'Password must include ${missing.join(', ')}.';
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
                  maxLength: _isRegistering ? 80 : null,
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
                    if (_isRegistering &&
                        !RegExp(r'^[A-Za-z0-9._-]{3,80}$')
                            .hasMatch(value.trim())) {
                      return 'Use 3 to 80 letters, numbers, dots, underscores, or hyphens.';
                    }
                    return null;
                  },
                ),
                if (_isRegistering) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    maxLength: 255,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                          .hasMatch(email)) {
                        return 'Enter a valid email address.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: !_showPassword,
                  textInputAction: _isRegistering
                      ? TextInputAction.next
                      : TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? 'Hide password'
                          : 'Show password',
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  onFieldSubmitted: (_) {
                    if (!_isRegistering) _submit();
                  },
                  validator: _isRegistering
                      ? _passwordValidationMessage
                      : (value) => value == null || value.isEmpty
                            ? 'Enter your password.'
                            : null,
                ),
                if (_isRegistering) ...[
                  const SizedBox(height: 8),
                  ..._passwordRequirements.map(
                    (requirement) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(
                            requirement.value
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            size: 18,
                            color: requirement.value
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            requirement.key,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: !_showConfirmPassword,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: 'Confirm Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _showConfirmPassword
                            ? 'Hide password'
                            : 'Show password',
                        onPressed: () => setState(
                          () => _showConfirmPassword = !_showConfirmPassword,
                        ),
                        icon: Icon(
                          _showConfirmPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Confirm your password.';
                      }
                      if (value != _passwordController.text) {
                        return 'Passwords do not match.';
                      }
                      return null;
                    },
                  ),
                ],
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
