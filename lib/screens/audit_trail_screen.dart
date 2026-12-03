import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/pagination_controls.dart';
import '../widgets/soil_widgets.dart';

class AuditTrailScreen extends StatefulWidget {
  const AuditTrailScreen({super.key});

  @override
  State<AuditTrailScreen> createState() => _AuditTrailScreenState();
}

class _AuditTrailScreenState extends State<AuditTrailScreen> {
  List<AuditLogRecord> _entries = const [];
  PageResult<AuditLogRecord> _pageData = PageResult<AuditLogRecord>.empty();
  final TextEditingController _searchController = TextEditingController();
  int _page = 1;
  String _search = '';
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
      final result = await ApiService.instance.fetchAuditLogs(
        page: requestedPage,
        pageSize: 12,
        search: _search,
      );
      if (!mounted) return;
      setState(() {
        _pageData = result;
        _entries = result.items;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('System Audit Trail'),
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
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search audit entries',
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
                else if (_entries.isEmpty)
                  const Card(
                    child: ListTile(
                      title: Text('No audited transactions yet.'),
                    ),
                  )
                else
                  for (final entry in _entries)
                    Card(
                      child: ExpansionTile(
                        leading: const Icon(Icons.receipt_long_outlined),
                        title: Text(entry.action),
                        subtitle: Text(
                          '${entry.actorEmail ?? 'System'}'
                          '${entry.actorRole == null ? '' : ' · ${entry.actorRole}'}\n'
                          '${entry.targetType}'
                          '${entry.targetId == null ? '' : ' #${entry.targetId}'}'
                          ' · ${_formatTimestamp(entry.createdAt)}',
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          16,
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: SelectableText(
                              entry.details?.trim().isNotEmpty == true
                                  ? entry.details!
                                  : 'No additional details recorded.',
                            ),
                          ),
                          if (entry.actorId != null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text('Actor ID: ${entry.actorId}'),
                            ),
                        ],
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

  String _formatTimestamp(DateTime value) {
    final local = value.toLocal();
    final date = formatScanDate(local);
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final second = local.second.toString().padLeft(2, '0');
    return '$date $hour:$minute:$second';
  }
}
