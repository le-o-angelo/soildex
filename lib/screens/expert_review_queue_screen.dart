import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/pagination_controls.dart';
import '../widgets/soil_widgets.dart';

class ExpertReviewQueueScreen extends StatefulWidget {
  const ExpertReviewQueueScreen({super.key});

  @override
  State<ExpertReviewQueueScreen> createState() =>
      _ExpertReviewQueueScreenState();
}

class _ExpertReviewQueueScreenState extends State<ExpertReviewQueueScreen> {
  List<SoilScanRecord> _scans = const [];
  PageResult<SoilScanRecord> _pageData = PageResult<SoilScanRecord>.empty();
  final Set<int> _busyScans = <int>{};
  final Map<int, TextEditingController> _reviewNotes = {};
  final TextEditingController _searchController = TextEditingController();
  int _page = 1;
  String _search = '';
  bool _loading = true;
  String? _error;

  static const _rejectionPresets = <String>[
    'Invalid or inconsistent sensor data',
    'Coordinates outside target zone',
    'Duplicate / test entry',
  ];

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  @override
  void dispose() {
    for (final controller in _reviewNotes.values) {
      controller.dispose();
    }
    _searchController.dispose();
    super.dispose();
  }

  TextEditingController _notesController(int scanId) {
    return _reviewNotes.putIfAbsent(scanId, TextEditingController.new);
  }

  Future<void> _loadQueue({int? page}) async {
    final requestedPage = page ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiService.instance.fetchPendingReviews(
        page: requestedPage,
        pageSize: 12,
        search: _search,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _pageData = result;
        _scans = result.items;
        _page = result.page;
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

  Future<void> _review(
    SoilScanRecord scan,
    String status,
    String notes, {
    String? rejectionReason,
  }) async {
    setState(() => _busyScans.add(scan.id));
    try {
      final updated = await ApiService.instance.reviewScan(
        scanId: scan.id,
        status: status,
        reviewNotes: notes.trim().isEmpty ? null : notes.trim(),
        rejectionReason: rejectionReason,
      );
      if (!mounted) {
        return;
      }
      showSoilMessage(
        context,
        status == 'approved'
            ? 'Scan #${updated.id} approved and added to Cabadbaran heatmap'
            : 'Scan #${updated.id} rejected',
      );
      await _loadQueue();
    } catch (error) {
      if (!mounted) {
        return;
      }
      showSoilError(
        context,
        error,
        onRetry: () =>
            _review(scan, status, notes, rejectionReason: rejectionReason),
      );
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    } finally {
      if (mounted) {
        setState(() => _busyScans.remove(scan.id));
      }
    }
  }

  Future<void> _reject(SoilScanRecord scan) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    const customOption = 'Other (custom reason)';
    String? reasonChoice;
    try {
      final reason = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: SoilDialogTitle(child: Text('Reject Scan #${scan.id}')),
            content: SizedBox(
              width: 440,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: reasonChoice,
                        decoration: const InputDecoration(
                          labelText: 'Rejection reason',
                        ),
                        validator: (value) =>
                            value == null ? 'Select a rejection reason.' : null,
                        items: [
                          for (final reason in _rejectionPresets)
                            DropdownMenuItem(
                              value: reason,
                              child: Text(reason),
                            ),
                          const DropdownMenuItem(
                            value: customOption,
                            child: Text(customOption),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => reasonChoice = value);
                          }
                        },
                      ),
                      if (reasonChoice == customOption) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: controller,
                          autofocus: true,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 4000,
                          decoration: const InputDecoration(
                            labelText: 'Custom reason',
                            hintText:
                                'Explain why this scan cannot be approved.',
                            alignLabelWithHint: true,
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter a rejection reason.'
                              : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!(formKey.currentState?.validate() ?? false)) {
                    return;
                  }
                  Navigator.pop(
                    dialogContext,
                    reasonChoice == customOption
                        ? controller.text.trim()
                        : reasonChoice!,
                  );
                },
                child: const Text('Confirm Reject'),
              ),
            ],
          ),
        ),
      );
      if (reason != null && mounted) {
        await _review(scan, 'rejected', '', rejectionReason: reason);
      }
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expert Review Queue'),
        actions: const [LogoutButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: RefreshIndicator(
            onRefresh: _loadQueue,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search pending scans or submitters',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Apply search',
                      onPressed: () {
                        _search = _searchController.text.trim();
                        _loadQueue(page: 1);
                      },
                      icon: const Icon(Icons.arrow_forward),
                    ),
                  ),
                  onSubmitted: (value) {
                    _search = value.trim();
                    _loadQueue(page: 1);
                  },
                ),
                if (_pageData.total > 0 && _error == null)
                  PaginationControls(
                    page: _pageData.page,
                    totalPages: _pageData.totalPages,
                    total: _pageData.total,
                    hasNext: _pageData.hasNext,
                    hasPrev: _pageData.hasPrev,
                    loading: _loading,
                    onPageChanged: (page) => _loadQueue(page: page),
                  ),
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
                        onPressed: _loadQueue,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  )
                else if (_scans.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.task_alt),
                      title: Text('Review queue is clear'),
                      subtitle: Text('Submitted scans will appear here.'),
                    ),
                  )
                else
                  for (final scan in _scans) ...[
                    Card(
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
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                const Chip(label: Text('Pending review')),
                              ],
                            ),
                            Text(
                              'pH ${scan.ph} · EC ${scan.ec} · '
                              'Moisture ${scan.moisture}% · '
                              '${formatScanDate(scan.createdAt)}',
                            ),
                            const SizedBox(height: 8),
                            Text('Coordinates: ${_coordinateLabel(scan)}'),
                            Text('Submitted by: ${_submitterLabel(scan)}'),
                            Text(
                              'Predicted grade: ${scan.cropRelativeGrade} '
                              '(${formatPercent(scan.cropRelativePercent)}%)',
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _notesController(scan.id),
                              enabled: !_busyScans.contains(scan.id),
                              minLines: 2,
                              maxLines: 3,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Review notes (optional)',
                                hintText: 'Add context for this decision',
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (_busyScans.contains(scan.id)) ...[
                              const LinearProgressIndicator(),
                              const SizedBox(height: 12),
                            ],
                            Wrap(
                              spacing: 12,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _busyScans.contains(scan.id)
                                      ? null
                                      : () => _reject(scan),
                                  icon: const Icon(Icons.close),
                                  label: const Text('Reject'),
                                ),
                                FilledButton.icon(
                                  onPressed: _busyScans.contains(scan.id)
                                      ? null
                                      : () => _review(
                                          scan,
                                          'approved',
                                          _notesController(scan.id).text,
                                        ),
                                  icon: const Icon(Icons.check),
                                  label: const Text('Approve'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                if (_pageData.total > 0 && _error == null)
                  PaginationControls(
                    page: _pageData.page,
                    totalPages: _pageData.totalPages,
                    total: _pageData.total,
                    hasNext: _pageData.hasNext,
                    hasPrev: _pageData.hasPrev,
                    loading: _loading,
                    onPageChanged: (page) => _loadQueue(page: page),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _coordinateLabel(SoilScanRecord scan) {
    final latitude = scan.latitude;
    final longitude = scan.longitude;
    if (latitude == null || longitude == null) {
      return 'Not provided';
    }
    return '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
  }

  String _submitterLabel(SoilScanRecord scan) {
    final name = scan.ownerName;
    final email = scan.ownerEmail;
    if (name != null && name.isNotEmpty) {
      return email == null || email.isEmpty ? name : '$name ($email)';
    }
    return scan.userId > 0 ? 'User #${scan.userId}' : 'Anonymous submission';
  }
}
