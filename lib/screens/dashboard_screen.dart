import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';
import '../widgets/survey_prompt_card.dart';
import 'admin_survey_analytics_screen.dart';
import 'admin_logs_screen.dart';
import 'audit_trail_screen.dart';
import 'cabadbaran_heatmap_screen.dart';
import 'expert_review_queue_screen.dart';
import 'issue_logs_screen.dart';
import 'methodology_screen.dart';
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
          ? ApiService.instance.fetchPendingReviews(pageSize: 1)
          : Future.value(PageResult<SoilScanRecord>.empty(pageSize: 1));
      final results = await Future.wait<Object>([scanFuture, pendingFuture]);
      if (!mounted) {
        return;
      }
      setState(() {
        _scans = results[0] as List<SoilScanRecord>;
        _pendingReviewCount = (results[1] as PageResult<SoilScanRecord>).total;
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
    await logOut(context);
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
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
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
        title: const Text('SoilDex'),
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
          const LogoutButton(),
        ],
      ),
      body: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _AgriculturalBackdropPainter()),
            ),
          ),
          isDesktop
              ? _buildDesktopBody(
                  user: user,
                  isAdmin: isAdmin,
                  canReview: canReview,
                  latestGrade: latestGrade,
                  personalCount: personalCount,
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 920),
                    child: RefreshIndicator(
                      onRefresh: _loadScans,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          _dashboardHeader(user),
                          const SizedBox(height: 12),
                          _dashboardActions(),
                          const SizedBox(height: 12),
                          _methodologyShortcut(),
                          const SizedBox(height: 12),
                          const SurveyPromptCard(),
                          const SizedBox(height: 16),
                          const CabadbaranHeatmapScreen(embedded: true),
                          if (_notificationError != null) ...[
                            const SizedBox(height: 8),
                            Card(
                              child: ListTile(
                                leading: const Icon(
                                  Icons.notifications_off_outlined,
                                ),
                                title: Text(
                                  'Could not load notifications: $_notificationError',
                                ),
                                trailing: TextButton.icon(
                                  onPressed: _loadNotifications,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.cloud_off_outlined),
                                title: Text(
                                  'Could not load scan summaries: $_error',
                                ),
                                trailing: TextButton.icon(
                                  onPressed: _loadScans,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry'),
                                ),
                              ),
                            ),
                          ],
                          if (isAdmin) ...[
                            const SizedBox(height: 24),
                            Text(
                              'Admin Controls',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 12),
                            _ShortcutTile(
                              icon: Icons.manage_accounts_outlined,
                              title: 'User & Role Management',
                              subtitle:
                                  'Manage user, expert, and admin access.',
                              onTap: () =>
                                  _open(const UserRoleManagementScreen()),
                            ),
                            const SizedBox(height: 8),
                            _ShortcutTile(
                              icon: Icons.fact_check_outlined,
                              title: 'All User Logs',
                              subtitle:
                                  'Inspect scans and correct values or status.',
                              onTap: () => _open(const AdminLogsScreen()),
                            ),
                            const SizedBox(height: 8),
                            _ShortcutTile(
                              icon: Icons.history_edu_outlined,
                              title: 'System Audit Trail',
                              subtitle:
                                  'Review audited transactions across the app.',
                              onTap: () => _open(const AuditTrailScreen()),
                            ),
                            const SizedBox(height: 8),
                            _ShortcutTile(
                              icon: Icons.poll_outlined,
                              title: 'Survey Analytics',
                              subtitle:
                                  'Review user feedback and survey settings.',
                              onTap: () =>
                                  _open(const AdminSurveyAnalyticsScreen()),
                            ),
                          ],
                          if (canReview) ...[
                            const SizedBox(height: 24),
                            Text(
                              'Expert Controls',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 12),
                            _ShortcutTile(
                              icon: Icons.fact_check_outlined,
                              title: 'Expert Curation Queue',
                              subtitle: 'Approve or reject submitted community scans.',
                              badge: _loading ? null : _pendingReviewCount,
                              onTap: () =>
                                  _open(const ExpertReviewQueueScreen()),
                            ),
                            const SizedBox(height: 8),
                            _ShortcutTile(
                              icon: Icons.report_problem_outlined,
                              title: 'Issue Logs',
                              subtitle:
                                  'Review and resolve user-reported problems.',
                              onTap: () => _open(const IssueLogsScreen()),
                            ),
                          ],
                          const SizedBox(height: 24),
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
                              final columns = constraints.maxWidth >= 680
                                  ? 3
                                  : 2;
                              const gap = 12.0;
                              final cardWidth =
                                  (constraints.maxWidth - gap * (columns - 1)) /
                                  columns;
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
                                    showParameterHelp: true,
                                  ),
                                  _SummaryCard(
                                    width: cardWidth,
                                    label: canReview
                                        ? 'Pending review'
                                        : 'Personal logs',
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
                                subtitle: Text(
                                  'Saved readings will appear here.',
                                ),
                              ),
                            )
                          else
                            for (final scan in _scans.take(5))
                              Card(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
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
                                        onPressed: () =>
                                            _reportIssue(scanId: scan.id),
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
                                                _submittingScanIds.contains(
                                                  scan.id,
                                                )
                                                ? null
                                                : () => _submitForReview(scan),
                                            icon:
                                                _submittingScanIds.contains(
                                                  scan.id,
                                                )
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.fact_check_outlined,
                                                  ),
                                            label: Text(
                                              _submittingScanIds.contains(
                                                    scan.id,
                                                  )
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
        ],
      ),
      bottomNavigationBar: isDesktop
          ? null
          : NavigationBar(
              selectedIndex: 0,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.map_outlined),
                  label: 'Heatmap',
                ),
                NavigationDestination(
                  icon: Icon(Icons.add_a_photo_outlined),
                  label: 'New scan',
                ),
                NavigationDestination(
                  icon: Icon(Icons.history),
                  label: 'My logs',
                ),
              ],
              onDestinationSelected: (index) {
                switch (index) {
                  case 1:
                    _open(const CabadbaranHeatmapScreen());
                    break;
                  case 2:
                    _open(const ScanScreen());
                    break;
                  case 3:
                    _open(const PreviousLogsScreen());
                    break;
                }
              },
            ),
    );
  }

  Widget _dashboardHeader(UserProfile? user) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SoilDex Dashboard',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Cabadbaran City',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                CircleAvatar(
                  child: Text(
                    (user?.username.isNotEmpty == true
                            ? user!.username[0]
                            : 'U')
                        .toUpperCase(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Welcome, ${user?.username ?? 'there'}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                RoleBadge(role: user?.role ?? 'user'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopBody({
    required UserProfile? user,
    required bool isAdmin,
    required bool canReview,
    required String latestGrade,
    required int personalCount,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final compactRail = MediaQuery.sizeOf(context).width < 1200;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: compactRail ? 72 : 248,
            child: Card(
              color: colorScheme.surfaceContainerLow,
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  if (compactRail)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Icon(Icons.grass, size: 28),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Text(
                        'Workspace',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  if (isAdmin) ...[
                    if (!compactRail)
                      _navigationSectionHeader('Admin Controls'),
                    _desktopNavigationTile(
                      Icons.manage_accounts_outlined,
                      'User & Role Management',
                      () => _open(const UserRoleManagementScreen()),
                      compact: compactRail,
                    ),
                    _desktopNavigationTile(
                      Icons.fact_check_outlined,
                      'All User Logs',
                      () => _open(const AdminLogsScreen()),
                      compact: compactRail,
                    ),
                    _desktopNavigationTile(
                      Icons.history_edu_outlined,
                      'System Audit Trail',
                      () => _open(const AuditTrailScreen()),
                      compact: compactRail,
                    ),
                    _desktopNavigationTile(
                      Icons.poll_outlined,
                      'Survey Analytics',
                      () => _open(const AdminSurveyAnalyticsScreen()),
                      compact: compactRail,
                    ),
                  ],
                  if (canReview) ...[
                    if (!compactRail)
                      _navigationSectionHeader('Expert Controls'),
                    _desktopNavigationTile(
                      Icons.fact_check_outlined,
                      'Expert Curation Queue',
                      () => _open(const ExpertReviewQueueScreen()),
                      badge: _loading ? null : _pendingReviewCount,
                      compact: compactRail,
                    ),
                    _desktopNavigationTile(
                      Icons.report_problem_outlined,
                      'Issue Logs',
                      () => _open(const IssueLogsScreen()),
                      compact: compactRail,
                    ),
                  ],
                  _desktopNavigationTile(
                    Icons.map_outlined,
                    'Cabadbaran Heatmap',
                    () => _open(const CabadbaranHeatmapScreen()),
                    compact: compactRail,
                  ),
                  _desktopNavigationTile(
                    Icons.add_a_photo_outlined,
                    'New Soil Scan',
                    () => _open(const ScanScreen()),
                    compact: compactRail,
                  ),
                  _desktopNavigationTile(
                    Icons.history,
                    'My Logs',
                    () => _open(const PreviousLogsScreen()),
                    compact: compactRail,
                  ),
                  _desktopNavigationTile(
                    Icons.info_outline,
                    'Methodology & Model',
                    () => _open(const MethodologyScreen()),
                    compact: compactRail,
                  ),
                  _desktopNavigationTile(
                    Icons.flag_outlined,
                    'Report an Issue',
                    _reportIssue,
                    compact: compactRail,
                  ),
                  const Divider(height: 24),
                  if (compactRail)
                    IconButton(
                      tooltip: 'Logout',
                      onPressed: _logOut,
                      icon: const Icon(Icons.logout),
                    )
                  else
                    ListTile(
                      leading: const Icon(Icons.logout),
                      title: const Text('Logout'),
                      onTap: _logOut,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: RefreshIndicator(
              onRefresh: _loadScans,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  _dashboardHeader(user),
                  const SizedBox(height: 12),
                  _dashboardActions(),
                  const SizedBox(height: 12),
                  _methodologyShortcut(),
                  const SizedBox(height: 12),
                  const SurveyPromptCard(),
                  const SizedBox(height: 16),
                  const CabadbaranHeatmapScreen(embedded: true),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.cloud_off_outlined),
                        title: Text('Could not load scan summaries: $_error'),
                        trailing: TextButton.icon(
                          onPressed: _loadScans,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Retry'),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    'Recent logs',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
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
                        child: ListTile(
                          title: Text(scan.cropName),
                          subtitle: Text(
                            'pH ${scan.ph} · ${scan.generalGrade} · '
                            '${formatScanDate(scan.createdAt)}',
                          ),
                          trailing: SubmissionStatusBadge(status: scan.status),
                        ),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: compactRail ? 240 : 288,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'At a glance',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  _SummaryCard(
                    width: double.infinity,
                    label: 'Total scans',
                    value: _loading ? '…' : '${_scans.length}',
                    icon: Icons.biotech_outlined,
                  ),
                  _SummaryCard(
                    width: double.infinity,
                    label: 'Latest soil grade',
                    value: _loading ? '…' : latestGrade,
                    icon: Icons.grade_outlined,
                    showParameterHelp: true,
                  ),
                  _SummaryCard(
                    width: double.infinity,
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
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.notifications_outlined),
                      title: const Text('Notifications'),
                      subtitle: _notificationError == null
                          ? Text('$_unreadNotificationCount unread')
                          : const Text('Unable to load notifications'),
                      onTap: _showNotifications,
                    ),
                  ),
                  if (canReview) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Expert Controls',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    _ShortcutTile(
                      icon: Icons.fact_check_outlined,
                      title: 'Expert Curation Queue',
                      subtitle: 'Submitted community scans awaiting review.',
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
                  if (isAdmin) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Admin Controls',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    _ShortcutTile(
                      icon: Icons.manage_accounts_outlined,
                      title: 'User & Role Management',
                      subtitle: 'Manage user, expert, and admin access.',
                      onTap: () => _open(const UserRoleManagementScreen()),
                    ),
                    const SizedBox(height: 8),
                    _ShortcutTile(
                      icon: Icons.fact_check_outlined,
                      title: 'All User Logs',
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
                  if (_notificationError != null)
                    Card(
                      child: ListTile(
                        title: Text('Notification error: $_notificationError'),
                        trailing: IconButton(
                          onPressed: _loadNotifications,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dashboardActions() {
    Widget scanButton() => FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      onPressed: () => _open(const ScanScreen()),
      icon: const Icon(Icons.add_a_photo_outlined),
      label: const Text('New Soil Scan'),
    );

    Widget logsButton() => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
      onPressed: () => _open(const PreviousLogsScreen()),
      icon: const Icon(Icons.history),
      label: const Text('My Logs'),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 440) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [scanButton(), const SizedBox(height: 8), logsButton()],
          );
        }
        return Row(
          children: [
            Expanded(child: scanButton()),
            const SizedBox(width: 12),
            Expanded(child: logsButton()),
          ],
        );
      },
    );
  }

  Widget _methodologyShortcut() {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.model_training_outlined),
        title: const Text('How SoilDex works'),
        subtitle: const Text('Methodology, crop ratings, and model details'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(const MethodologyScreen()),
      ),
    );
  }

  Widget _navigationSectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _desktopNavigationTile(
    IconData icon,
    String title,
    VoidCallback onTap, {
    int? badge,
    bool compact = false,
  }) {
    if (compact) {
      return IconButton(
        tooltip: title,
        onPressed: onTap,
        icon: Badge(
          isLabelVisible: badge != null && badge > 0,
          label: Text('${badge ?? 0}'),
          child: Icon(icon),
        ),
      );
    }
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: badge != null && badge > 0
          ? Badge(label: Text('$badge'))
          : null,
      onTap: onTap,
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.width,
    required this.label,
    required this.value,
    required this.icon,
    this.showParameterHelp = false,
  });

  final double width;
  final String label;
  final String value;
  final IconData icon;
  final bool showParameterHelp;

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
              Row(
                children: [
                  Expanded(child: Text(label)),
                  if (showParameterHelp) const SoilParameterHelpButton(),
                ],
              ),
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

class _AgriculturalBackdropPainter extends CustomPainter {
  const _AgriculturalBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()..color = const Color(0xFF718354).withValues(alpha: 0.10),
    );

    final fields = <Path>[
      Path()
        ..moveTo(size.width * 0.02, size.height * 0.04)
        ..lineTo(size.width * 0.47, size.height * 0.02)
        ..lineTo(size.width * 0.43, size.height * 0.46)
        ..lineTo(size.width * 0.03, size.height * 0.51)
        ..close(),
      Path()
        ..moveTo(size.width * 0.51, size.height * 0.03)
        ..lineTo(size.width * 0.98, size.height * 0.08)
        ..lineTo(size.width * 0.95, size.height * 0.48)
        ..lineTo(size.width * 0.48, size.height * 0.43)
        ..close(),
      Path()
        ..moveTo(size.width * 0.04, size.height * 0.56)
        ..lineTo(size.width * 0.45, size.height * 0.49)
        ..lineTo(size.width * 0.48, size.height * 0.96)
        ..lineTo(size.width * 0.02, size.height * 0.93)
        ..close(),
      Path()
        ..moveTo(size.width * 0.52, size.height * 0.5)
        ..lineTo(size.width * 0.97, size.height * 0.55)
        ..lineTo(size.width * 0.99, size.height * 0.97)
        ..lineTo(size.width * 0.51, size.height * 0.94)
        ..close(),
    ];
    final fieldColors = [
      const Color(0xFF66834A),
      const Color(0xFF9A9A57),
      const Color(0xFF79945A),
      const Color(0xFF52784C),
    ];
    for (var index = 0; index < fields.length; index++) {
      final field = fields[index];
      canvas.drawPath(
        field,
        Paint()..color = fieldColors[index].withValues(alpha: 0.10),
      );
      canvas.save();
      canvas.clipPath(field);
      final rows = Path();
      for (var row = -2; row < 20; row++) {
        final x = size.width * row / 18;
        rows
          ..moveTo(x, 0)
          ..cubicTo(
            x + size.width * 0.04,
            size.height * 0.3,
            x - size.width * 0.03,
            size.height * 0.7,
            x + size.width * 0.01,
            size.height,
          );
      }
      canvas.drawPath(
        rows,
        Paint()
          ..color = const Color(0xFF365E3B).withValues(alpha: 0.10)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      canvas.restore();
    }

    final treePaint = Paint()
      ..color = const Color(0xFF315C3A).withValues(alpha: 0.10);
    for (var row = 0; row < 7; row++) {
      for (var column = 0; column < 12; column++) {
        if ((row * 3 + column * 5) % 4 == 0) continue;
        final center = Offset(
          size.width * (0.035 + column * 0.083),
          size.height * (0.035 + row * 0.145),
        );
        canvas.drawCircle(center, size.shortestSide * 0.012, treePaint);
        canvas.drawCircle(
          center.translate(
            size.shortestSide * 0.009,
            size.shortestSide * 0.006,
          ),
          size.shortestSide * 0.006,
          treePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AgriculturalBackdropPainter oldDelegate) =>
      false;
}
