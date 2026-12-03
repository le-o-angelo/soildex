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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: !loading && hasPrev
                ? () => onPageChanged(page - 1)
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              'Page $page of $visiblePageCount · $total total',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: !loading && hasNext
                ? () => onPageChanged(page + 1)
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}
