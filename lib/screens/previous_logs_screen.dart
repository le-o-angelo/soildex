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
                      child: ListTile(
                        title: Text(scan.cropName),
                        subtitle: Text(
                          'pH ${scan.ph} · ${scan.generalGrade} · '
                          '${_reviewStatusLabel(scan.status)}\n'
                          '${formatScanDate(scan.createdAt)}',
                        ),
                        isThreeLine: true,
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
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _reviewStatusLabel(String? status) {
  switch (status) {
    case 'pending_review':
      return 'Pending expert review';
    case 'approved':
      return 'Approved';
    case 'rejected':
      return 'Rejected';
    default:
      return 'Personal log';
  }
}
