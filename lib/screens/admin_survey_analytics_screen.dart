import 'package:flutter/material.dart';

import '../models/survey_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

class AdminSurveyAnalyticsScreen extends StatefulWidget {
  const AdminSurveyAnalyticsScreen({super.key});

  @override
  State<AdminSurveyAnalyticsScreen> createState() =>
      _AdminSurveyAnalyticsScreenState();
}

class _AdminSurveyAnalyticsScreenState
    extends State<AdminSurveyAnalyticsScreen> {
  SurveyAnalytics? _analytics;
  bool _loading = true;
  bool _updating = false;
  String? _error;

  bool get _isAdmin => ApiService.instance.currentUser?.role == 'admin';

  @override
  void initState() {
    super.initState();
    if (_isAdmin) _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (!_isAdmin) return;
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final analytics = await ApiService.instance.fetchSurveyAnalytics();
      if (!mounted) return;
      setState(() {
        _analytics = analytics;
        _loading = false;
        _error = null;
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

  Future<void> _setSurveyStopped(bool stopped) async {
    if (_updating) return;
    setState(() => _updating = true);
    try {
      final accepted = await ApiService.instance.updateSurveyAcceptance(
        !stopped,
      );
      if (mounted && _analytics != null) {
        setState(
          () => _analytics = _analytics!.copyWith(surveyActive: accepted),
        );
      }
      await _load(showLoading: false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              stopped
                  ? 'New survey invitations are stopped.'
                  : 'New survey invitations are enabled.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () =>
              _error = error is ApiException ? error.message : error.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Survey Analytics')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Admin role required to view survey analytics.'),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Survey Analytics'),
        actions: [
          IconButton(
            tooltip: 'Refresh analytics',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _analytics == null
              ? _LoadError(message: _error!, onRetry: _load)
              : _buildAnalytics(context, _analytics!),
        ),
      ),
    );
  }

  Widget _buildAnalytics(BuildContext context, SurveyAnalytics analytics) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('First-20-Users Feedback', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text(
          'Responses are private to administrators. The cohort is based on '
          'recorded self-registration order; survey invitations are offered '
          'after a member’s first scan.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(_error!),
              trailing: TextButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: SwitchListTile(
            value: !analytics.surveyActive,
            onChanged: _updating ? null : _setSurveyStopped,
            title: const Text('Stop Giving Survey to New Users'),
            subtitle: Text(
              analytics.surveyActive
                  ? 'New eligible users can be invited after their first scan. '
                        'Already offered surveys remain available.'
                  : 'No new survey invitations will be created. '
                        'Already offered surveys remain available.',
            ),
            secondary: _updating
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    analytics.surveyActive
                        ? Icons.campaign_outlined
                        : Icons.campaign,
                  ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 720 ? 3 : 1;
            const gap = 12.0;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                _MetricCard(
                  width: width,
                  label: 'Eligible cohort',
                  value:
                      '${analytics.eligibleCohortCount} / ${analytics.cohortLimit}',
                  icon: Icons.groups_outlined,
                ),
                _MetricCard(
                  width: width,
                  label: 'Total submissions',
                  value: '${analytics.totalSubmissions}',
                  icon: Icons.assignment_turned_in_outlined,
                ),
                _MetricCard(
                  width: width,
                  label: 'Response rate',
                  value: '${analytics.responseRatePercent.toStringAsFixed(1)}%',
                  icon: Icons.percent_outlined,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Text('Scores by question', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (analytics.questions.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.bar_chart_outlined),
              title: Text('No survey ratings yet'),
            ),
          )
        else
          for (final question in analytics.questions) ...[
            _QuestionCard(question: question),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 16),
        Text('Recent responses', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (analytics.recentResponses.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.forum_outlined),
              title: Text('No responses have been submitted.'),
            ),
          )
        else
          for (final response in analytics.recentResponses) ...[
            _ResponseCard(response: response),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Could not load survey analytics: $message'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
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
      child: StatCard(label: label, value: value, icon: icon),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.question});

  final SurveyQuestionAnalytics question;

  @override
  Widget build(BuildContext context) {
    final totalResponses = question.distribution.values.fold<int>(
      0,
      (total, count) => total + count,
    );
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    question.label,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  question.averageScore == null
                      ? 'No ratings'
                      : '${question.averageScore!.toStringAsFixed(2)} / 5',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (var score = 1; score <= 5; score++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(width: 28, child: Text('$score')),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: totalResponses == 0
                            ? 0
                            : (question.distribution[score] ?? 0) /
                                  totalResponses,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${question.distribution[score] ?? 0}',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ResponseCard extends StatelessWidget {
  const _ResponseCard({required this.response});

  final SurveyResponseSummary response;

  @override
  Widget build(BuildContext context) {
    final submitted = response.submittedAt
        ?.toLocal()
        .toString()
        .split('.')
        .first;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              response.scanId == null
                  ? response.username
                  : '${response.username} · Scan #${response.scanId}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (submitted != null) ...[
              const SizedBox(height: 4),
              Text(submitted, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in response.ratings.entries)
                  Chip(
                    label: Text('${_ratingLabel(entry.key)}: ${entry.value}/5'),
                  ),
              ],
            ),
            if (response.comment?.isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Text(response.comment!),
            ],
          ],
        ),
      ),
    );
  }

  String _ratingLabel(String key) => switch (key) {
    'scan_flow_ease' => 'Scan flow',
    'ranking_clarity' => 'Rankings',
    'map_usability' => 'Map',
    'decision_usefulness' => 'Usefulness',
    'overall_satisfaction' => 'Satisfaction',
    _ => key,
  };
}
