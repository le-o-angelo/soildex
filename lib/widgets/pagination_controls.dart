import 'package:flutter/material.dart';

class PaginationControls extends StatelessWidget {
  const PaginationControls({
    required this.page,
    required this.totalPages,
    required this.total,
    required this.hasNext,
    required this.hasPrev,
    required this.loading,
    required this.onPageChanged,
    super.key,
  });

  final int page;
  final int totalPages;
  final int total;
  final bool hasNext;
  final bool hasPrev;
  final bool loading;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final visiblePageCount = totalPages == 0 ? 1 : totalPages;
    final pageLabel = Text(
      'Page $page of $visiblePageCount · $total total',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium,
    );
    final previousButton = OutlinedButton.icon(
      onPressed: !loading && hasPrev ? () => onPageChanged(page - 1) : null,
      icon: const Icon(Icons.chevron_left),
      label: const Text('Previous'),
    );
    final nextButton = OutlinedButton(
      onPressed: !loading && hasNext ? () => onPageChanged(page + 1) : null,
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Next'),
          SizedBox(width: 8),
          Icon(Icons.chevron_right),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 460) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                pageLabel,
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: previousButton),
                    const SizedBox(width: 8),
                    Expanded(child: nextButton),
                  ],
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              previousButton,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: pageLabel,
                ),
              ),
              nextButton,
            ],
          ),
        );
      },
    );
  }
}
