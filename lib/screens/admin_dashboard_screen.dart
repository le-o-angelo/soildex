import 'package:flutter/material.dart';

import '../models/mock_data.dart' show SoilScan;
import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../theme/soil_theme.dart';
import '../widgets/soil_widgets.dart';
import 'dashboard_screen.dart';
import 'issue_logs_screen.dart';
import 'report_screen.dart';
import 'scan_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  bool _loading = true;
  String? _error;
  AdminOverview? _overview;
  List<SoilScanRecord> _scans = const [];
  String? _cropFilter;
  String? _gradeFilter;
  final Set<int> _busyUsers = <int>{};
  bool _oversight = true;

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
      final overview = await ApiService.instance.fetchOverview();
      final scans = await ApiService.instance.fetchScans();
      if (!mounted) {
        return;
      }
      setState(() {
        _overview = overview;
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

  Future<void> _openTestScan() async {
    setState(() => _oversight = false);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (context) => const ScanScreen()),
    );
    if (!mounted) {
      return;
    }
    setState(() => _oversight = true);
    await _load();
  }

  List<SoilScanRecord> get _visibleScans {
    return _scans.where((scan) {
      final cropOk = _cropFilter == null || scan.cropName == _cropFilter;
      final gradeOk = _gradeFilter == null || scan.generalGrade == _gradeFilter;
      return cropOk && gradeOk;
    }).toList();
  }

  Future<void> _deleteScan(SoilScanRecord scan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: SoilDialogTitle(child: const Text('Delete this scan?')),
          content: Text(
            'Remove the ${scan.cropName} reading'
            '${scan.ownerName == null ? '' : ' from ${scan.ownerName}'}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await ApiService.instance.deleteScan(scan.id);
      if (!mounted) {
        return;
      }
      showSoilMessage(context, 'Scan deleted.');
      await _load();
    } catch (error) {
      if (!mounted) {
        return;
      }
      showSoilError(context, error);
    }
  }

  Future<void> _setRole(UserProfile user, bool makeAdmin) async {
    setState(() => _busyUsers.add(user.id));
    try {
      final updated = await ApiService.instance.updateRole(
        userId: user.id,
        role: makeAdmin ? 'admin' : 'user',
      );
      if (!mounted) {
        return;
      }
      if (updated.id == ApiService.instance.currentUser?.id &&
          !updated.isAdmin) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute<void>(
            builder: (context) => const DashboardScreen(),
          ),
          (route) => false,
        );
        return;
      }
      showSoilMessage(
        context,
        makeAdmin
            ? 'Promoted ${updated.username} to Admin'
            : 'Changed ${updated.username} role to User',
      );
      await _load();
    } catch (error) {
      if (!mounted) {
        return;
      }
      showSoilError(context, error, onRetry: () => _setRole(user, makeAdmin));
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
    final user = ApiService.instance.currentUser;
    final overview = _overview;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin Oversight'),
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              tooltip: 'Issue Logs',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (context) => const IssueLogsScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.report_problem_outlined),
            ),
            const LogoutButton(),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Field scans'),
              Tab(text: 'Users'),
            ],
          ),
        ),
        body: SoilPageBody(
          maxWidth: 1040,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hello, ${user?.fullName ?? 'admin'}',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: soilForest,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment<bool>(
                          value: true,
                          label: Text('Oversight'),
                          icon: Icon(Icons.insights_outlined),
                        ),
                        ButtonSegment<bool>(
                          value: false,
                          label: Text('Test scan'),
                          icon: Icon(Icons.science_outlined),
                        ),
                      ],
                      selected: {_oversight},
                      onSelectionChanged: (selection) {
                        if (!selection.first) {
                          _openTestScan();
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    if (_loading && overview == null)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null && overview == null)
                      _Notice(message: _error!, onRetry: _load)
                    else if (overview != null)
                      KpiWrap(
                        children: [
                          StatCard(
                            label: 'Total Farmers',
                            value: '${overview.totalFarmers}',
                            icon: Icons.groups_outlined,
                          ),
                          StatCard(
                            label: 'Total Scans',
                            value: '${overview.totalScans}',
                            icon: Icons.biotech_outlined,
                          ),
                          StatCard(
                            label: 'Average Soil Score',
                            value:
                                '${formatPercent(overview.averageCropRating)}%',
                            icon: Icons.speed_outlined,
                          ),
                          StatCard(
                            label: 'Top Crop',
                            value: overview.topCrop,
                            icon: Icons.grass_outlined,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: TabBarView(children: [_scanTab(), _userTab()])),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scanTab() {
    final crops = _scans.map((scan) => scan.cropName).toSet().toList()..sort();
    final visible = _visibleScans;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  initialValue: _cropFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Crop'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All crops'),
                    ),
                    for (final crop in crops)
                      DropdownMenuItem<String?>(value: crop, child: Text(crop)),
                  ],
                  onChanged: (value) => setState(() => _cropFilter = value),
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String?>(
                  initialValue: _gradeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Grade'),
                  items: const [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All grades'),
                    ),
                    DropdownMenuItem(value: 'A', child: Text('A')),
                    DropdownMenuItem(value: 'B', child: Text('B')),
                    DropdownMenuItem(value: 'C', child: Text('C')),
                    DropdownMenuItem(value: 'D', child: Text('D')),
                  ],
                  onChanged: (value) => setState(() => _gradeFilter = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (visible.isEmpty)
            const _Notice(message: 'No scans match these filters.')
          else
            for (final scan in visible) ...[
              Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (context) => ReportScreen(
                          scan: SoilScan(
                            cropName: scan.cropName,
                            scannedAt: scan.createdAt,
                            ph: scan.ph,
                            ec: scan.ec,
                            moisture: scan.moisture,
                            temperature: scan.temperature,
                            visualSoilClass: scan.visualSoilClass,
                            generalGrade: scan.generalGrade,
                            cropRelativeGrade: scan.cropRelativeGrade,
                            remediationTip: scan.remediationTip,
                            cropRatings: scan.cropRatings,
                            scanId: scan.id,
                            cropId: scan.cropType,
                          ),
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                scan.cropName,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            GradeBadge(grade: scan.generalGrade),
                            IconButton(
                              tooltip: 'Delete scan',
                              onPressed: () => _deleteScan(scan),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: gradeD,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${scan.ownerName ?? 'Unknown'} · ${scan.ownerEmail ?? ''}',
                        ),
                        Text(
                          '${formatScanDate(scan.createdAt)} · pH ${scan.ph}',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  Widget _userTab() {
    final users = _overview?.users ?? const <UserProfile>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          if (_loading && users.isEmpty)
            const Center(child: CircularProgressIndicator())
          else if (users.isEmpty)
            const _Notice(message: 'No registered users yet.')
          else
            for (final user in users) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(user.email),
                            if (user.createdAt != null)
                              Text('Joined ${formatScanDate(user.createdAt!)}'),
                          ],
                        ),
                      ),
                      RoleBadge(role: user.role),
                      _busyUsers.contains(user.id)
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Switch(
                              value: user.role == 'admin',
                              onChanged: (value) => _setRole(user, value),
                            ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
