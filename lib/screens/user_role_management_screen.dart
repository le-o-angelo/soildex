import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

class UserRoleManagementScreen extends StatefulWidget {
  const UserRoleManagementScreen({super.key});

  @override
  State<UserRoleManagementScreen> createState() =>
      _UserRoleManagementScreenState();
}

class _UserRoleManagementScreenState extends State<UserRoleManagementScreen> {
  static const List<String> _roles = ['user', 'expert', 'admin'];

  List<UserProfile> _users = const [];
  final Set<int> _busyUsers = <int>{};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await ApiService.instance.fetchUsers();
      if (!mounted) {
        return;
      }
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error is ApiException ? error.message : error.toString();
        _loading = false;
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  Future<void> _setRole(UserProfile user, String role) async {
    setState(() => _busyUsers.add(user.id));
    try {
      final updated = await ApiService.instance.updateRole(
        userId: user.id,
        role: role,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _users = [
          for (final existing in _users)
            if (existing.id == updated.id) updated else existing,
        ];
      });
      showSoilMessage(
        context,
        role == 'expert' || role == 'admin'
            ? 'Promoted ${updated.username} to ${userRoleLabel(role)}'
            : 'Changed ${updated.username} role to User',
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      showSoilError(context, error, onRetry: () => _setRole(user, role));
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    } finally {
      if (mounted) {
        setState(() => _busyUsers.remove(user.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = ApiService.instance.currentUser?.id;
    return Scaffold(
      appBar: AppBar(
        title: const Text('User Role Management'),
        actions: const [LogoutButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: RefreshIndicator(
            onRefresh: _loadUsers,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  Card(
                    child: ListTile(
                      title: Text(_error!),
                      trailing: IconButton(
                        onPressed: _loadUsers,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  )
                else if (_users.isEmpty)
                  const Card(
                    child: ListTile(title: Text('No registered users')),
                  )
                else
                  for (final user in _users)
                    Card(
                      child: ListTile(
                        title: Text(user.username),
                        subtitle: Text(user.email),
                        trailing: SizedBox(
                          width: 140,
                          child: _busyUsers.contains(user.id)
                              ? const Center(
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : DropdownButtonFormField<String>(
                                  initialValue: user.role,
                                  decoration: const InputDecoration(
                                    labelText: 'Role',
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  items: [
                                    for (final role in _roles)
                                      DropdownMenuItem(
                                        value: role,
                                        child: Text(userRoleLabel(role)),
                                      ),
                                  ],
                                  onChanged:
                                      _busyUsers.contains(user.id) ||
                                          user.id == currentUserId
                                      ? null
                                      : (role) {
                                          if (role != null &&
                                              role != user.role) {
                                            _setRole(user, role);
                                          }
                                        },
                                ),
                        ),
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

String userRoleLabel(String role) {
  switch (role) {
    case 'admin':
      return 'Admin';
    case 'expert':
      return 'Expert';
    default:
      return 'User';
  }
}
