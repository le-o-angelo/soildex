import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

class ExpertReviewQueueScreen extends StatefulWidget {
  const ExpertReviewQueueScreen({super.key});

  @override
  State<ExpertReviewQueueScreen> createState() =>
      _ExpertReviewQueueScreenState();
}

class _ExpertReviewQueueScreenState extends State<ExpertReviewQueueScreen> {
  List<SoilScanRecord> _scans = const [];
  final Set<int> _busyScans = <int>{};
  final Map<int, TextEditingController> _reviewNotes = {};
  bool _loading = true;
  String? _error;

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
    super.dispose();
  }

  TextEditingController _notesController(int scanId) {
    return _reviewNotes.putIfAbsent(scanId, TextEditingController.new);
  }

  Future<void> _loadQueue() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scans = await ApiService.instance.fetchPendingReviews();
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

  Future<void> _review(
    SoilScanRecord scan,
    String status,
    String notes,
  ) async {
    setState(() => _busyScans.add(scan.id));
    try {
      await ApiService.instance.reviewScan(
        scanId: scan.id,
        status: status,
        reviewNotes: notes.trim().isEmpty ? null : notes.trim(),
      );
      if (!mounted) {
        return;
      }
      showSoilMessage(
        context,
        status == 'approved' ? 'Scan approved.' : 'Scan rejected.',
      );
      await _loadQueue();
    } catch (error) {
      if (!mounted) {
        return;
      }
      showSoilError(context, error);
    } finally {
      if (mounted) {
        setState(() => _busyScans.remove(scan.id));
      }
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
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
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
                            Text(
                              'Coordinates: ${_coordinateLabel(scan)}',
                            ),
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
                            Wrap(
                              spacing: 12,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _busyScans.contains(scan.id)
                                      ? null
                                      : () => _review(
                                          scan,
                                          'rejected',
                                          _notesController(scan.id).text,
                                        ),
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
