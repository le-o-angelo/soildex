import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/pagination_controls.dart';
import '../widgets/soil_widgets.dart';

class AdminLogsScreen extends StatefulWidget {
  const AdminLogsScreen({super.key});

  @override
  State<AdminLogsScreen> createState() => _AdminLogsScreenState();
}

class _AdminLogsScreenState extends State<AdminLogsScreen> {
  List<SoilScanRecord> _scans = const [];
  PageResult<SoilScanRecord> _pageData = PageResult<SoilScanRecord>.empty();
  final Set<int> _busyScans = {};
  final TextEditingController _searchController = TextEditingController();
  int _page = 1;
  String _search = '';
  String? _statusFilter;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int? page}) async {
    final requestedPage = page ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiService.instance.fetchAdminScans(
        page: requestedPage,
        pageSize: 12,
        search: _search,
        status: _statusFilter,
      );
      if (!mounted) return;
      setState(() {
        _pageData = result;
        _scans = result.items;
        _page = result.page;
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

  Future<void> _editScan(SoilScanRecord scan) async {
    final formKey = GlobalKey<FormState>();
    final controllers = <String, TextEditingController>{
      'ph': TextEditingController(text: '${scan.ph}'),
      'ec': TextEditingController(text: '${scan.ec}'),
      'moisture': TextEditingController(text: '${scan.moisture}'),
      'temperature': TextEditingController(text: '${scan.temperature}'),
      'latitude': TextEditingController(text: scan.latitude?.toString() ?? ''),
      'longitude': TextEditingController(
        text: scan.longitude?.toString() ?? '',
      ),
      'review_notes': TextEditingController(text: scan.reviewNotes ?? ''),
    };
    var status = scan.status ?? 'personal_only';
    Map<String, Object?>? values;
    try {
      values = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: SoilDialogTitle(child: Text('Override Scan #${scan.id}')),
            content: SizedBox(
              width: 460,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final entry in const [
                        ('ph', 'pH', 0.0, 14.0),
                        ('ec', 'EC (dS/m)', 0.0, 20.0),
                        ('moisture', 'Moisture (%)', 0.0, 100.0),
                        ('temperature', 'Temperature (°C)', -10.0, 60.0),
                        ('latitude', 'Latitude', -90.0, 90.0),
                        ('longitude', 'Longitude', -180.0, 180.0),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextFormField(
                            controller: controllers[entry.$1],
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: InputDecoration(
                              labelText: entry.$2,
                              helperText:
                                  entry.$1 == 'latitude' ||
                                      entry.$1 == 'longitude'
                                  ? 'Leave blank to remove the coordinate.'
                                  : null,
                            ),
                            validator: (value) => _validateNumber(
                              value,
                              label: entry.$2,
                              min: entry.$3,
                              max: entry.$4,
                              optional:
                                  entry.$1 == 'latitude' ||
                                  entry.$1 == 'longitude',
                            ),
                          ),
                        ),
                      DropdownButtonFormField<String>(
                        initialValue: status,
                        decoration: const InputDecoration(
                          labelText: 'Submission status',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'personal_only',
                            child: Text('Personal'),
                          ),
                          DropdownMenuItem(
                            value: 'pending_review',
                            child: Text('Pending review'),
                          ),
                          DropdownMenuItem(
                            value: 'approved',
                            child: Text('Approved'),
                          ),
                          DropdownMenuItem(
                            value: 'rejected',
                            child: Text('Rejected'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => status = value);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: controllers['review_notes'],
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 4000,
                        decoration: const InputDecoration(
                          labelText: 'Review notes',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  final patch = _buildOverrideValues(scan, controllers, status);
                  if (patch != null) {
                    Navigator.pop(context, patch);
                  }
                },
                child: const Text('Save overrides'),
              ),
            ],
          ),
        ),
      );
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
    final overrideValues = values;
    if (overrideValues == null || overrideValues.isEmpty || !mounted) return;

    setState(() => _busyScans.add(scan.id));
    try {
      final updated = await ApiService.instance.overrideScan(
        scanId: scan.id,
        values: overrideValues,
      );
      if (!mounted) return;
      setState(() {
        _scans = [
          for (final existing in _scans)
            if (existing.id == updated.id)
              updated.withOwnerDetailsFrom(existing)
            else
              existing,
        ];
      });
      showSoilMessage(context, 'Scan #${scan.id} overrides saved');
    } catch (error) {
      if (!mounted) return;
      showSoilError(
        context,
        error,
        onRetry: () => _saveOverride(scan, overrideValues),
      );
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    } finally {
      if (mounted) setState(() => _busyScans.remove(scan.id));
    }
  }

  Future<void> _saveOverride(
    SoilScanRecord scan,
    Map<String, Object?> values,
  ) async {
    setState(() => _busyScans.add(scan.id));
    try {
      final updated = await ApiService.instance.overrideScan(
        scanId: scan.id,
        values: values,
      );
      if (!mounted) return;
      setState(() {
        _scans = [
          for (final existing in _scans)
            if (existing.id == updated.id)
              updated.withOwnerDetailsFrom(existing)
            else
              existing,
        ];
      });
      showSoilMessage(context, 'Scan #${scan.id} overrides saved');
    } catch (error) {
      if (mounted) {
        showSoilError(context, error);
        if (error is ApiException && error.statusCode == 401) {
          await logOut(context);
        }
      }
    } finally {
      if (mounted) setState(() => _busyScans.remove(scan.id));
    }
  }

  Map<String, Object?>? _buildOverrideValues(
    SoilScanRecord scan,
    Map<String, TextEditingController> controllers,
    String status,
  ) {
    final values = <String, Object?>{};
    for (final field in const [
      'ph',
      'ec',
      'moisture',
      'temperature',
      'latitude',
      'longitude',
    ]) {
      final current = switch (field) {
        'ph' => scan.ph,
        'ec' => scan.ec,
        'moisture' => scan.moisture,
        'temperature' => scan.temperature,
        'latitude' => scan.latitude,
        _ => scan.longitude,
      };
      final input = controllers[field]!.text.trim();
      if (input.isEmpty) {
        if (current != null) values[field] = null;
      } else {
        final parsed = double.tryParse(input);
        if (parsed == null || !parsed.isFinite) return null;
        if (current != parsed) values[field] = parsed;
      }
    }
    if (status != scan.status) values['submission_status'] = status;
    final notes = controllers['review_notes']!.text;
    if (notes != (scan.reviewNotes ?? '')) values['review_notes'] = notes;
    return values;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('All User Logs & Overrides'),
        actions: const [LogoutButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Search scans or submitters',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          tooltip: 'Apply search',
                          onPressed: () {
                            _search = _searchController.text.trim();
                            _load(page: 1);
                          },
                          icon: const Icon(Icons.arrow_forward),
                        ),
                      ),
                      onSubmitted: (value) {
                        _search = value.trim();
                        _load(page: 1);
                      },
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _statusFilter ?? '',
                        decoration: const InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem(
                            value: '',
                            child: Text('All statuses'),
                          ),
                          DropdownMenuItem(
                            value: 'personal_only',
                            child: Text('Personal'),
                          ),
                          DropdownMenuItem(
                            value: 'pending_review',
                            child: Text('Pending'),
                          ),
                          DropdownMenuItem(
                            value: 'approved',
                            child: Text('Approved'),
                          ),
                          DropdownMenuItem(
                            value: 'rejected',
                            child: Text('Rejected'),
                          ),
                        ],
                        onChanged: (value) {
                          _statusFilter = value == null || value.isEmpty
                              ? null
                              : value;
                          _load(page: 1);
                        },
                      ),
                    ),
                  ],
                ),
                if (_pageData.total > 0 && _error == null)
                  PaginationControls(
                    page: _pageData.page,
                    totalPages: _pageData.totalPages,
                    total: _pageData.total,
                    hasNext: _pageData.hasNext,
                    hasPrev: _pageData.hasPrev,
                    loading: _loading,
                    onPageChanged: (page) => _load(page: page),
                  ),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_error != null)
                  Card(
                    child: ListTile(
                      title: Text(_error!),
                      trailing: IconButton(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  )
                else if (_scans.isEmpty)
                  const Card(
                    child: ListTile(title: Text('No user scans found.')),
                  )
                else
                  for (final scan in _scans)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Scan #${scan.id} · ${scan.cropName}',
                              ),
                              subtitle: Text(
                                '${scan.ownerName ?? 'Unknown user'}'
                                '${scan.ownerEmail == null ? '' : ' · ${scan.ownerEmail}'}\n'
                                'pH ${scan.ph} · EC ${scan.ec} · '
                                'Moisture ${scan.moisture}% · '
                                '${formatScanDate(scan.createdAt)}',
                              ),
                              trailing: SubmissionStatusBadge(
                                status: scan.status,
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: _busyScans.contains(scan.id)
                                    ? null
                                    : () => _editScan(scan),
                                icon: _busyScans.contains(scan.id)
                                    ? const SizedBox(
                                        height: 16,
                                        width: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.edit_outlined),
                                label: const Text('Override values / status'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                if (_pageData.total > 0 && _error == null)
                  PaginationControls(
                    page: _pageData.page,
                    totalPages: _pageData.totalPages,
                    total: _pageData.total,
                    hasNext: _pageData.hasNext,
                    hasPrev: _pageData.hasPrev,
                    loading: _loading,
                    onPageChanged: (page) => _load(page: page),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String? _validateNumber(
  String? value, {
  required String label,
  required double min,
  required double max,
  required bool optional,
}) {
  final text = value?.trim() ?? '';
  if (text.isEmpty && optional) return null;
  final parsed = double.tryParse(text);
  if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
    return '$label must be between $min and $max.';
  }
  return null;
}
