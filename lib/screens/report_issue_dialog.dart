import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

const _issueCategories = <String>[
  'Sensor / BLE Error',
  'GPS / Map Issue',
  'Incorrect Soil Rating',
  'App Bug',
];

Future<bool> showReportIssueDialog(BuildContext context, {int? scanId}) async {
  final formKey = GlobalKey<FormState>();
  final descriptionController = TextEditingController();
  var category = _issueCategories.first;
  var submitting = false;
  String? error;

  try {
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: SoilDialogTitle(
            child: Text(
              scanId == null ? 'Report an Issue' : 'Report Scan Issue',
            ),
          ),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: category,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        for (final item in _issueCategories)
                          DropdownMenuItem(value: item, child: Text(item)),
                      ],
                      onChanged: submitting
                          ? null
                          : (value) {
                              if (value != null) {
                                setDialogState(() => category = value);
                              }
                            },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: descriptionController,
                      enabled: !submitting,
                      minLines: 3,
                      maxLines: 6,
                      maxLength: 5000,
                      decoration: const InputDecoration(
                        labelText: 'What happened?',
                        hintText: 'Describe the issue so our team can help.',
                        alignLabelWithHint: true,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter a description.';
                        }
                        return null;
                      },
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    if (submitting) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: submitting
                  ? null
                  : () async {
                      if (!(formKey.currentState?.validate() ?? false)) {
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        error = null;
                      });
                      try {
                        await ApiService.instance.createIssue(
                          category: category,
                          description: descriptionController.text.trim(),
                          scanId: scanId,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (issueError) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            submitting = false;
                            error = issueError is ApiException
                                ? issueError.message
                                : issueError.toString();
                          });
                        }
                      }
                    },
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );
    return submitted == true;
  } finally {
    descriptionController.dispose();
  }
}
