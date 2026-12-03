import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/pagination_controls.dart';
import '../widgets/soil_widgets.dart';

class IssueLogsScreen extends StatefulWidget {
  const IssueLogsScreen({super.key, this.initialIssueId});

  final int? initialIssueId;

  @override
  State<IssueLogsScreen> createState() => _IssueLogsScreenState();
}

class _IssueLogsScreenState extends State<IssueLogsScreen> {
  List<IssueReport> _issues = const [];
  PageResult<IssueReport> _pageData = PageResult<IssueReport>.empty();
  final Set<int> _busyIssues = {};
  final TextEditingController _searchController = TextEditingController();
  int _page = 1;
  String _search = '';
  String? _statusFilter;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadIssues();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadIssues({int? page}) async {
    final requestedPage = page ?? _page;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiService.instance.fetchIssues(
        page: requestedPage,
        pageSize: 12,
        search: _search,
        status: _statusFilter,
      );
      if (!mounted) return;
      setState(() {
        _pageData = result;
        _issues = result.items;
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

  Future<void> _resolve(IssueReport issue) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? notes;
    try {
      notes = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: SoilDialogTitle(child: Text('Resolve Issue #${issue.id}')),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: TextFormField(
                  controller: controller,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 4000,
                  decoration: const InputDecoration(
                    labelText: 'Resolution notes',
                    hintText: 'Describe how this issue was addressed.',
                    alignLabelWithHint: true,
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter resolution notes.'
                      : null,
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
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialogContext, controller.text.trim());
                }
              },
              child: const Text('Resolve Issue'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
    if (notes == null || !mounted) return;

    setState(() => _busyIssues.add(issue.id));
    try {
      final updated = await ApiService.instance.resolveIssue(
        issueId: issue.id,
        resolutionNotes: notes,
      );
      if (!mounted) return;
      setState(() {
        _issues = [
          for (final item in _issues)
            if (item.id == updated.id) updated else item,
        ];
      });
      showSoilMessage(context, 'Issue #${updated.id} resolved.');
      if (_statusFilter == 'open') {
        await _loadIssues(page: _page);
      }
    } catch (error) {
      if (!mounted) return;
      showSoilError(context, error, onRetry: () => _resolve(issue));
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    } finally {
      if (mounted) setState(() => _busyIssues.remove(issue.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Issue Logs'),
        actions: const [LogoutButton()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: RefreshIndicator(
            onRefresh: _loadIssues,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search issue reports',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Apply search',
                      onPressed: () {
                        _search = _searchController.text.trim();
                        _loadIssues(page: 1);
                      },
                      icon: const Icon(Icons.arrow_forward),
                    ),
                  ),
                  onSubmitted: (value) {
                    _search = value.trim();
                    _loadIssues(page: 1);
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _statusFilter ?? '',
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('All statuses')),
                      DropdownMenuItem(value: 'open', child: Text('Open')),
                      DropdownMenuItem(
                        value: 'resolved',
                        child: Text('Resolved'),
                      ),
                    ],
                    onChanged: (value) {
                      _statusFilter = value == null || value.isEmpty
                          ? null
                          : value;
                      _loadIssues(page: 1);
                    },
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
                    onPageChanged: (page) => _loadIssues(page: page),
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
                        onPressed: _loadIssues,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                  )
                else if (_issues.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.task_alt),
                      title: Text('No reported issues'),
                      subtitle: Text('New reports will appear here.'),
                    ),
                  )
                else
                  for (final issue in _issues) ...[
                    Card(
                      color: issue.id == widget.initialIssueId
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${issue.category} · #${issue.id}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    issue.status == 'resolved'
                                        ? 'Resolved'
                                        : 'Open',
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${issue.reporterName ?? 'Unknown reporter'}'
                              '${issue.reporterEmail == null ? '' : ' · ${issue.reporterEmail}'}',
                            ),
                            if (issue.scanId != null)
                              Text('Related scan: #${issue.scanId}'),
                            Text(formatScanDate(issue.createdAt)),
                            const SizedBox(height: 8),
                            Text(issue.description),
                            if (issue.resolutionNotes != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                'Resolution',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(issue.resolutionNotes!),
                              if (issue.resolvedByUsername != null)
                                Text('Resolved by ${issue.resolvedByUsername}'),
                            ],
                            if (issue.status != 'resolved') ...[
                              const SizedBox(height: 12),
                              Align(
                                alignment: Alignment.centerRight,
                                child: FilledButton.icon(
                                  onPressed: _busyIssues.contains(issue.id)
                                      ? null
                                      : () => _resolve(issue),
                                  icon: _busyIssues.contains(issue.id)
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.task_alt),
                                  label: const Text('Resolve Issue'),
                                ),
                              ),
                            ],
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
                    onPageChanged: (page) => _loadIssues(page: page),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
