import 'package:flutter/material.dart';

import '../models/mock_data.dart' show SoilScan;
import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';
import 'report_screen.dart';

class PreviousLogsScreen extends StatefulWidget {
  const PreviousLogsScreen({super.key});

  @override
  State<PreviousLogsScreen> createState() => _PreviousLogsScreenState();
}

class _PreviousLogsScreenState extends State<PreviousLogsScreen> {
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
                  for (final scan in _scans)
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
                                    ),
                                  ),
                                ),
                              );
                            },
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
