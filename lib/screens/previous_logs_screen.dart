import 'package:flutter/material.dart';

import '../models/mock_data.dart' show SoilScan;
import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/pagination_controls.dart';
import '../widgets/soil_widgets.dart';
import '../widgets/crop_rankings_button.dart';
import 'report_issue_dialog.dart';
import 'report_screen.dart';

class PreviousLogsScreen extends StatefulWidget {
  const PreviousLogsScreen({super.key});

  @override
  State<PreviousLogsScreen> createState() => _PreviousLogsScreenState();
}

class _PreviousLogsScreenState extends State<PreviousLogsScreen> {
  static const int _pageSize = 10;

  List<SoilScanRecord> _scans = const [];
  int _page = 1;
  bool _loading = true;
  String? _error;
  final Set<int> _submittingScanIds = {};

  int get _totalPages {
    final totalPages = (_scans.length + _pageSize - 1) ~/ _pageSize;
    return totalPages == 0 ? 1 : totalPages;
  }

  List<SoilScanRecord> get _currentPageScans {
    final start = (_page - 1) * _pageSize;
    return _scans.skip(start).take(_pageSize).toList();
  }

  Widget _paginationControls() {
    return PaginationControls(
      page: _page,
      totalPages: _totalPages,
      total: _scans.length,
      hasNext: _page < _totalPages,
      hasPrev: _page > 1,
      loading: _loading,
      onPageChanged: (page) => setState(() => _page = page),
    );
  }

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
        _page = _page.clamp(1, _totalPages).toInt();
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

  Future<void> _reportScanIssue(SoilScanRecord scan) async {
    final submitted = await showReportIssueDialog(context, scanId: scan.id);
    if (submitted && mounted) {
      showSoilMessage(context, 'Issue report submitted.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Previous Logs'),
        actions: const [LogoutButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: RefreshIndicator(
            onRefresh: _loadScans,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                if (_scans.isNotEmpty && _error == null) _paginationControls(),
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
                        onPressed: _loadScans,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  )
                else if (_scans.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.history),
                      title: Text('No soil scans yet'),
                      subtitle: Text('Your saved readings will appear here.'),
                    ),
                  )
                else
                  for (final scan in _currentPageScans)
                    Card(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ListTile(
                            title: Text(scan.cropName),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'pH ${scan.ph} · ${scan.generalGrade}\n'
                                  '${formatScanDate(scan.createdAt)}',
                                ),
                                const SizedBox(height: 8),
                                SubmissionStatusBadge(status: scan.status),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (context) => ReportScreen(
                                    scan: SoilScan(
                                      scanId: scan.id,
                                      cropId: scan.cropType,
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
                                      status: scan.status,
                                      latitude: scan.latitude,
                                      longitude: scan.longitude,
                                      cropRatings: scan.cropRatings,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: CropRankingsButton(
                                scanId: scan.id,
                                cropRatings: scan.cropRatings,
                              ),
                            ),
                          ),
                          if (scan.status == 'rejected' ||
                              (scan.status == 'approved' &&
                                  scan.reviewNotes?.trim().isNotEmpty == true))
                            Container(
                              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: scan.status == 'rejected'
                                    ? Colors.red.shade50
                                    : Colors.green.shade50,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: scan.status == 'rejected'
                                      ? Colors.red.shade200
                                      : Colors.green.shade200,
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    scan.status == 'rejected'
                                        ? Icons.info_outline
                                        : Icons.check_circle_outline,
                                    color: scan.status == 'rejected'
                                        ? Colors.red.shade800
                                        : Colors.green.shade800,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${scan.status == 'rejected' ? 'Expert rejection reason' : 'Expert approval notes'}: '
                                      '${scan.reviewNotes?.trim().isNotEmpty == true ? scan.reviewNotes!.trim() : 'No reason was provided.'}',
                                      style: TextStyle(
                                        color: scan.status == 'rejected'
                                            ? Colors.red.shade900
                                            : Colors.green.shade900,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (scan.canSubmitForReview)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                              child: Align(
                                alignment: Alignment.centerRight,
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
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () => _reportScanIssue(scan),
                                icon: const Icon(Icons.flag_outlined),
                                label: const Text('Report a problem'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                if (_scans.isNotEmpty && _error == null) _paginationControls(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
