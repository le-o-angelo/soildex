import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';
import 'admin_logs_screen.dart';
import 'audit_trail_screen.dart';
import 'auth_screen.dart';
import 'cabadbaran_heatmap_screen.dart';
import 'expert_review_queue_screen.dart';
import 'issue_logs_screen.dart';
import 'notification_feed_sheet.dart';
import 'previous_logs_screen.dart';
import 'report_issue_dialog.dart';
import 'scan_screen.dart';
import 'user_role_management_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<SoilScanRecord> _scans = const [];
  bool _loading = true;
  String? _error;
  String? _notificationError;
  int _pendingReviewCount = 0;
  int _unreadNotificationCount = 0;
  final Set<int> _submittingScanIds = {};

  @override
  void initState() {
    super.initState();
    _loadScans();
    _loadNotifications();
  }

  Future<void> _loadScans() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = ApiService.instance.currentUser;
      final scanFuture = ApiService.instance.fetchScans();
      final pendingFuture = user?.role == 'expert' || user?.role == 'admin'
          ? ApiService.instance.fetchPendingReviews()
          : Future.value(const <SoilScanRecord>[]);
      final results = await Future.wait([scanFuture, pendingFuture]);
      if (!mounted) {
        return;
      }
      setState(() {
        _scans = results[0];
        _pendingReviewCount = results[1].length;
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

  Future<void> _loadNotifications() async {
    try {
      final feed = await ApiService.instance.fetchNotifications();
      if (mounted) {
        setState(() {
          _unreadNotificationCount = feed.unreadCount;
          _notificationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _notificationError = error is ApiException
              ? error.message
              : error.toString();
        });
        if (error is ApiException && error.statusCode == 401) {
          await logOut(context);
        }
      }
    }
  }

  Future<void> _logOut() async {
    await ApiService.instance.clearSession();
    if (!mounted) {
      return;
    }
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute<void>(builder: (context) => const AuthScreen()),
      (route) => false,
    );
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (context) => screen),
    );
    if (mounted) {
      await _loadScans();
      await _loadNotifications();
    }
  }

  Future<void> _showNotifications() async {
    final notification = await showModalBottomSheet<SoilNotification>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const NotificationFeedSheet(),
    );
    if (!mounted) return;
    await _loadNotifications();
    if (notification == null) return;

    switch (notification.eventType) {
      case 'ROLE_PROMOTED':
        await _open(const ExpertReviewQueueScreen());
        break;
      case 'SCAN_APPROVED':
      case 'SCAN_REJECTED':
        await _open(const PreviousLogsScreen());
        break;
      case 'HEATMAP_UPDATED':
        await _open(const CabadbaranHeatmapScreen());
        break;
      case 'ISSUE_REPORTED':
        await _open(IssueLogsScreen(initialIssueId: notification.referenceId));
        break;
    }
  }

  Future<void> _reportIssue({int? scanId}) async {
    final submitted = await showReportIssueDialog(context, scanId: scanId);
    if (submitted && mounted) {
      showSoilMessage(context, 'Issue report submitted.');
    }
  }

  Future<void> _submitForReview(SoilScanRecord scan) async {
    setState(() => _submittingScanIds.add(scan.id));
    try {
      final updated = await ApiService.instance.submitScanForReview(scan.id);
      if (!mounted) {
        return;
      }
      setState(() {
        _scans = [
          for (final item in _scans) item.id == updated.id ? updated : item,
        ];
        _submittingScanIds.remove(scan.id);
      });
      showSoilMessage(context, 'Submitted for expert review');
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _submittingScanIds.remove(scan.id));
      showSoilError(context, error, onRetry: () => _submitForReview(scan));
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiService.instance.currentUser;
    final isAdmin = user?.role == 'admin';
    final isExpert = user?.role == 'expert';
    final canReview = isAdmin || isExpert;
    final latestGrade = _scans.isEmpty
        ? '—'
        : _scans.first.cropRelativeGrade.isEmpty
        ? '—'
        : _scans.first.cropRelativeGrade;
    final personalCount = _scans
        .where((scan) => scan.status == null || scan.status == 'personal_only')
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Report an Issue',
            onPressed: () => _reportIssue(),
            icon: const Icon(Icons.flag_outlined),
          ),
          IconButton(
            tooltip: 'Notifications',
            onPressed: _showNotifications,
            icon: Badge(
              isLabelVisible: _unreadNotificationCount > 0,
              label: Text('$_unreadNotificationCount'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          TextButton(onPressed: _logOut, child: const Text('Log Out')),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: RefreshIndicator(
            onRefresh: _loadScans,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  'Hello, ${user?.username ?? 'there'}',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text('${user?.roleLabel ?? 'User'} in Cabadbaran City'),
                const SizedBox(height: 20),
                const CabadbaranHeatmapScreen(embedded: true),
                if (_notificationError != null) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.notifications_off_outlined),
                      title: Text(
                        'Could not load notifications: $_notificationError',
                      ),
                      trailing: IconButton(
                        onPressed: _loadNotifications,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: Text('Could not load scan summaries: $_error'),
                      trailing: IconButton(
                        onPressed: _loadScans,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  ),
                ],
                if (isAdmin) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Admin oversight',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _ShortcutTile(
                    icon: Icons.manage_accounts_outlined,
                    title: 'User & Role Management',
                    subtitle: 'Manage user, expert, and admin access.',
                    onTap: () => _open(const UserRoleManagementScreen()),
                  ),
                  const SizedBox(height: 8),
                  _ShortcutTile(
                    icon: Icons.fact_check_outlined,
                    title: 'All User Logs & Overrides',
                    subtitle: 'Inspect and correct scan values or status.',
                    onTap: () => _open(const AdminLogsScreen()),
                  ),
                  const SizedBox(height: 8),
                  _ShortcutTile(
                    icon: Icons.history_edu_outlined,
                    title: 'System Audit Trail',
                    subtitle: 'Review audited transactions across the app.',
                    onTap: () => _open(const AuditTrailScreen()),
                  ),
                ],
                if (canReview) ...[
                  const SizedBox(height: 24),
                  Text(
                    isAdmin ? 'Review workflow' : 'Primary responsibility',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  _ShortcutTile(
                    icon: Icons.fact_check_outlined,
                    title: 'Expert Curation Queue',
                    subtitle: 'Approve or reject submitted community scans.',
                    badge: _loading ? null : _pendingReviewCount,
                    onTap: () => _open(const ExpertReviewQueueScreen()),
                  ),
                  const SizedBox(height: 8),
                  _ShortcutTile(
                    icon: Icons.report_problem_outlined,
                    title: 'Issue Logs',
                    subtitle: 'Review and resolve user-reported problems.',
                    onTap: () => _open(const IssueLogsScreen()),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  'Personal actions',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: Theme.of(context).textTheme.labelLarge,
                        ),
                        onPressed: () => _open(const ScanScreen()),
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('New Scan'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: Theme.of(context).textTheme.labelLarge,
                        ),
                        onPressed: () => _open(const PreviousLogsScreen()),
                        icon: const Icon(Icons.history),
                        label: const Text(
                          'My Logs / Submit for Review',
                          maxLines: 2,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _reportIssue(),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Report an Issue'),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Your soil activity',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 680 ? 3 : 2;
                    const gap = 12.0;
                    final cardWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        _SummaryCard(
                          width: cardWidth,
                          label: 'Total scans',
                          value: _loading ? '…' : '${_scans.length}',
                          icon: Icons.biotech_outlined,
                        ),
                        _SummaryCard(
                          width: cardWidth,
                          label: 'Latest soil grade',
                          value: _loading ? '…' : latestGrade,
                          icon: Icons.grade_outlined,
                        ),
                        _SummaryCard(
                          width: cardWidth,
                          label: canReview ? 'Pending review' : 'Personal logs',
                          value: _loading
                              ? '…'
                              : canReview
                              ? '$_pendingReviewCount'
                              : '$personalCount',
                          icon: canReview
                              ? Icons.hourglass_top_outlined
                              : Icons.person_outline,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                Text(
                  'Recent logs',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_scans.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.history),
                      title: Text('No soil scans yet'),
                      subtitle: Text('Saved readings will appear here.'),
                    ),
                  )
                else
                  for (final scan in _scans.take(5))
                    Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            title: Text(scan.cropName),
                            subtitle: Text(
                              'pH ${scan.ph} · ${scan.generalGrade} · '
                              '${formatScanDate(scan.createdAt)}',
                            ),
                            trailing: SubmissionStatusBadge(
                              status: scan.status,
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => _reportIssue(scanId: scan.id),
                              icon: const Icon(Icons.flag_outlined),
                              label: const Text('Report a problem'),
                            ),
                          ),
                          if (scan.canSubmitForReview)
                            Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  8,
                                ),
                                child: OutlinedButton.icon(
                                  onPressed:
                                      _submittingScanIds.contains(scan.id)
                                      ? null
                                      : () => _submitForReview(scan),
                                  icon: _submittingScanIds.contains(scan.id)
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.fact_check_outlined),
                                  label: Text(
                                    _submittingScanIds.contains(scan.id)
                                        ? 'Submitting…'
                                        : 'Submit for Review',
                                  ),
                                ),
                              ),
                            ),
                        ],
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.width,
    required this.label,
    required this.value,
    required this.icon,
  });

  final double width;
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon),
              const SizedBox(height: 8),
              Text(label),
              const SizedBox(height: 4),
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Row(
          children: [
            Expanded(child: Text(title)),
            if (badge != null)
              Badge(label: Text('$badge'), isLabelVisible: badge! > 0),
          ],
        ),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
