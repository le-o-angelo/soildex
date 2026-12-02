import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';
import 'auth_screen.dart';
import 'cabadbaran_heatmap_screen.dart';
import 'expert_review_queue_screen.dart';
import 'previous_logs_screen.dart';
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
  final Set<int> _submittingScanIds = {};

  @override
  void initState() {
    super.initState();
    _loadScans();
  }

  Future<void> _loadScans() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scans = await ApiService.instance.fetchScans();
      if (!mounted) {
        return;
      }
      setState(() {
        _scans = scans;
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Scan submitted for expert review.')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _submittingScanIds.remove(scan.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException
                ? error.message
                : 'Could not submit scan: $error',
          ),
        ),
      );
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  int _statusCount(String status) {
    return _scans.where((scan) => scan.status == status).length;
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiService.instance.currentUser;
    final isAdmin = user?.role == 'admin';
    final canReview = isAdmin || user?.role == 'expert';
    final latestGrade = _scans.isEmpty
        ? '—'
        : _scans.first.cropRelativeGrade.isEmpty
        ? '—'
        : _scans.first.cropRelativeGrade;
    final personalCount = _scans.where((scan) {
      return scan.status == null || scan.status == 'personal_only';
    }).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: _logOut, child: const Text('Log Out'))],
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
                Text('${user?.roleLabel ?? 'Farmer'} in Cabadbaran City'),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 168,
                      child: FilledButton.icon(
                        onPressed: () => _open(const ScanScreen()),
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('New Scan'),
                      ),
                    ),
                    SizedBox(
                      width: 168,
                      child: OutlinedButton.icon(
                        onPressed: () => _open(const PreviousLogsScreen()),
                        icon: const Icon(Icons.history),
                        label: const Text('Previous Logs'),
                      ),
                    ),
                  ],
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
                          label: 'Pending review',
                          value: _loading
                              ? '…'
                              : '${_statusCount('pending_review')}',
                          icon: Icons.hourglass_top_outlined,
                        ),
                        _SummaryCard(
                          width: cardWidth,
                          label: 'Approved',
                          value: _loading ? '…' : '${_statusCount('approved')}',
                          icon: Icons.verified_outlined,
                        ),
                        _SummaryCard(
                          width: cardWidth,
                          label: 'Personal logs',
                          value: _loading ? '…' : '$personalCount',
                          icon: Icons.person_outline,
                        ),
                      ],
                    );
                  },
                ),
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
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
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
                            if (scan.canSubmitForReview)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  8,
                                ),
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    onPressed:
                                        _submittingScanIds.contains(scan.id)
                                        ? null
                                        : () => _submitForReview(scan),
                                    icon: const Icon(Icons.fact_check_outlined),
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
                    ),
                const SizedBox(height: 24),
                Text(
                  'Explore SoilDex',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                _ShortcutTile(
                  icon: Icons.map_outlined,
                  title: 'Cabadbaran Heatmap',
                  subtitle: 'Explore approved soil scans around the city.',
                  onTap: () => _open(const CabadbaranHeatmapScreen()),
                ),
                if (canReview) ...[
                  const SizedBox(height: 12),
                  _ShortcutTile(
                    icon: Icons.fact_check_outlined,
                    title: 'Expert Review Queue',
                    subtitle: 'Review scans submitted by the community.',
                    onTap: () => _open(const ExpertReviewQueueScreen()),
                  ),
                ],
                if (isAdmin) ...[
                  const SizedBox(height: 12),
                  _ShortcutTile(
                    icon: Icons.manage_accounts_outlined,
                    title: 'User Role Management',
                    subtitle: 'Assign user, expert, and admin roles.',
                    onTap: () => _open(const UserRoleManagementScreen()),
                  ),
                ],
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
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
