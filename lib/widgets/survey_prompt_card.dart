import 'package:flutter/material.dart';

import '../screens/feedback_survey_screen.dart';
import '../services/api_service.dart';

class SurveyPromptCard extends StatefulWidget {
  const SurveyPromptCard({super.key, this.initiallyAvailable = false});

  final bool initiallyAvailable;

  @override
  State<SurveyPromptCard> createState() => _SurveyPromptCardState();
}

class _SurveyPromptCardState extends State<SurveyPromptCard> {
  bool _available = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _available = widget.initiallyAvailable;
    _loading = !widget.initiallyAvailable;
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    setState(() {
      _loading = !_available;
      _error = null;
    });
    try {
      final status = await ApiService.instance.fetchSurveyStatus();
      if (!mounted) return;
      setState(() {
        _available = status.available;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _takeSurvey() async {
    setState(() => _busy = true);
    try {
      await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (context) => const FeedbackSurveyScreen(),
        ),
      );
      if (mounted) await _loadStatus();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismiss() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiService.instance.dismissSurvey();
      if (mounted) setState(() => _available = false);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || (!_available && _error == null)) {
      return const SizedBox.shrink();
    }
    if (!_available) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.feedback_outlined),
          title: Text('Could not check the feedback survey: $_error'),
          trailing: TextButton.icon(
            onPressed: _loadStatus,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ),
      );
    }

    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Help improve SoilDex',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _busy ? null : _dismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Share a few ratings about your scan, crop rankings, and map. '
              'Your results and navigation are not interrupted.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                'Could not save your choice: $_error',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton(
                  onPressed: _busy ? null : _takeSurvey,
                  child: Text(_busy ? 'Please wait…' : 'Take Feedback Survey'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
