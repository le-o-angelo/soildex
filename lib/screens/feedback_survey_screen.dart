import 'package:flutter/material.dart';

import '../services/api_service.dart';

class FeedbackSurveyScreen extends StatefulWidget {
  const FeedbackSurveyScreen({super.key});

  @override
  State<FeedbackSurveyScreen> createState() => _FeedbackSurveyScreenState();
}

class _FeedbackSurveyScreenState extends State<FeedbackSurveyScreen> {
  static const _questions = <(String, String)>[
    (
      'scan_flow_ease',
      'It was easy to enter soil readings and pin the scan location.',
    ),
    (
      'ranking_clarity',
      'The crop suitability rankings and explanations were clear.',
    ),
    ('map_usability', 'The map and location controls were easy to use.'),
    (
      'decision_usefulness',
      'SoilDex gives useful information for soil and crop decisions.',
    ),
    ('overall_satisfaction', 'Overall, I am satisfied with SoilDex.'),
  ];

  final _commentController = TextEditingController();
  final Map<String, int> _ratings = {};
  bool _isSubmitting = false;
  bool _isDismissing = false;
  bool _dismissFailed = false;
  bool _completed = false;
  String? _error;

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    if (_ratings.length != _questions.length) {
      setState(() => _error = 'Choose a rating for each statement.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _dismissFailed = false;
      _error = null;
    });
    try {
      await ApiService.instance.submitSurveyResponse(
        ratings: _ratings,
        comment: _commentController.text.trim(),
      );
      if (!mounted) return;
      _completed = true;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _dismissAndExit() async {
    if (_isDismissing || _isSubmitting || _completed) return;
    setState(() {
      _isDismissing = true;
      _dismissFailed = false;
      _error = null;
    });
    try {
      await ApiService.instance.dismissSurvey();
      if (!mounted) return;
      _completed = true;
      Navigator.pop(context, false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _dismissFailed = true;
        _error =
            'Could not save your dismissal. Check your connection and try again. $error';
      });
    } finally {
      if (mounted) setState(() => _isDismissing = false);
    }
  }

  String _scaleLabel(int score) => switch (score) {
    1 => 'Strongly disagree',
    2 => 'Disagree',
    3 => 'Neither agree nor disagree',
    4 => 'Agree',
    5 => 'Strongly agree',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: _completed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _dismissAndExit();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('SoilDex Feedback'),
          actions: [
            IconButton(
              tooltip: 'Close',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: _isDismissing || _isSubmitting
                  ? null
                  : _dismissAndExit,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Help us improve SoilDex',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Select one response for each statement. Your feedback is '
                  'reviewed by SoilDex administrators.',
                ),
                const SizedBox(height: 8),
                const Text('1 = Strongly Disagree  ·  5 = Strongly Agree'),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: ListTile(
                      leading: const Icon(Icons.error_outline),
                      title: Text(_error!),
                      trailing: _isSubmitting || _isDismissing
                          ? null
                          : TextButton(
                              onPressed: _dismissFailed
                                  ? _dismissAndExit
                                  : _submit,
                              child: Text(
                                _dismissFailed ? 'Try again' : 'Retry',
                              ),
                            ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                for (final (key, prompt) in _questions) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            prompt,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var score = 1; score <= 5; score++)
                                _RatingChoice(
                                  score: score,
                                  label: _scaleLabel(score),
                                  selected: _ratings[key] == score,
                                  enabled: !_isSubmitting,
                                  onSelected: () {
                                    setState(() {
                                      _ratings[key] = score;
                                      _error = null;
                                    });
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: _commentController,
                      enabled: !_isSubmitting,
                      maxLength: 1000,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Optional comment',
                        hintText: 'Share any additional feedback',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _isSubmitting ? null : _submit,
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_outlined),
                  label: Text(
                    _isSubmitting ? 'Submitting…' : 'Submit feedback',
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

class _RatingChoice extends StatelessWidget {
  const _RatingChoice({
    required this.score,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final int score;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$score, $label',
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: enabled ? onSelected : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.primary : colors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? colors.primary : colors.outline,
              ),
            ),
            child: Text(
              '$score',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: selected ? colors.onPrimary : colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
