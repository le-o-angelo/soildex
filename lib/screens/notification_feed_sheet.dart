import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

class NotificationFeedSheet extends StatefulWidget {
  const NotificationFeedSheet({super.key});

  @override
  State<NotificationFeedSheet> createState() => _NotificationFeedSheetState();
}

class _NotificationFeedSheetState extends State<NotificationFeedSheet> {
  List<SoilNotification> _notifications = const [];
  int _unreadCount = 0;
  bool _loading = true;
  bool _markingAll = false;
  int? _openingId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final feed = await ApiService.instance.fetchNotifications();
      if (!mounted) return;
      setState(() {
        _notifications = feed.notifications;
        _unreadCount = feed.unreadCount;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException ? error.message : error.toString();
        _loading = false;
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  Future<void> _markAllRead() async {
    setState(() {
      _markingAll = true;
      _error = null;
    });
    try {
      await ApiService.instance.markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        _notifications = [
          for (final notification in _notifications)
            notification.copyWith(isRead: true),
        ];
        _unreadCount = 0;
        _markingAll = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException ? error.message : error.toString();
        _markingAll = false;
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  Future<void> _openNotification(SoilNotification notification) async {
    setState(() {
      _openingId = notification.id;
      _error = null;
    });
    try {
      final updated = notification.isRead
          ? notification
          : await ApiService.instance.markNotificationRead(notification.id);
      if (!mounted) return;
      Navigator.pop(context, updated);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _openingId = null;
        _error = error is ApiException ? error.message : error.toString();
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.78,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Notifications',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton(
                    onPressed: _unreadCount == 0 || _markingAll || _loading
                        ? null
                        : _markAllRead,
                    child: _markingAll
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Mark all read'),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (_error != null)
              MaterialBanner(
                content: Text(_error!),
                actions: [
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ],
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _notifications.isEmpty
                  ? const Center(child: Text('You are all caught up.'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      itemCount: _notifications.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final notification = _notifications[index];
                        final isOpening = _openingId == notification.id;
                        return Card(
                          color: notification.isRead
                              ? null
                              : Theme.of(context).colorScheme.primaryContainer
                                    .withValues(alpha: 0.45),
                          child: ListTile(
                            leading: Icon(
                              _notificationIcon(notification.eventType),
                            ),
                            title: Text(notification.title),
                            subtitle: Text(
                              '${notification.message}\n'
                              '${_dateTimeLabel(notification.createdAt)}',
                            ),
                            isThreeLine: true,
                            trailing: isOpening
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : notification.isRead
                                ? const Icon(Icons.chevron_right)
                                : const Icon(
                                    Icons.circle,
                                    size: 10,
                                    color: Colors.green,
                                  ),
                            onTap: _openingId != null
                                ? null
                                : () => _openNotification(notification),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _notificationIcon(String eventType) => switch (eventType) {
    'ROLE_PROMOTED' => Icons.verified_user_outlined,
    'SCAN_APPROVED' => Icons.check_circle_outline,
    'SCAN_REJECTED' => Icons.highlight_off,
    'HEATMAP_UPDATED' => Icons.map_outlined,
    'ISSUE_REPORTED' => Icons.report_problem_outlined,
    'ISSUE_RESOLVED' => Icons.task_alt,
    _ => Icons.notifications_outlined,
  };

  String _dateTimeLabel(DateTime dateTime) {
    final local = dateTime.toLocal();
    final date = formatScanDate(local);
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour < 12 ? 'AM' : 'PM';
    return '$date · $hour:$minute $period';
  }
}
