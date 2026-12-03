import 'package:flutter/material.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import 'soil_widgets.dart';

class CropRankingsButton extends StatelessWidget {
  const CropRankingsButton({
    super.key,
    required this.scanId,
    this.cropRatings = const {},
  });

  final int scanId;
  final Map<String, CropRating> cropRatings;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () {
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (context) =>
              _CropRankingsSheet(scanId: scanId, cropRatings: cropRatings),
        );
      },
      icon: const Icon(Icons.leaderboard_outlined),
      label: const Text('Compare Suitable Crops (Ranked)'),
    );
  }
}

class _CropRankingsSheet extends StatefulWidget {
  const _CropRankingsSheet({required this.scanId, required this.cropRatings});

  final int scanId;
  final Map<String, CropRating> cropRatings;

  @override
  State<_CropRankingsSheet> createState() => _CropRankingsSheetState();
}

class _CropRankingsSheetState extends State<_CropRankingsSheet> {
  List<CropRanking> _rankings = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.cropRatings.isEmpty) {
      _loadRankings();
    } else {
      _rankings = rankCropRatings(widget.cropRatings);
      _loading = false;
    }
  }

  Future<void> _loadRankings() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rankings = await ApiService.instance.fetchCropRankings(
        widget.scanId,
      );
      if (mounted) {
        setState(() {
          _rankings = rankings;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is ApiException ? error.message : error.toString();
          _loading = false;
        });
        if (error is ApiException && error.statusCode == 401) {
          await logOut(context);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.78;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Suitable crops, ranked',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh rankings',
                    onPressed: _loading ? null : _loadRankings,
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _loadRankings,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (_rankings.isEmpty)
              const Expanded(
                child: Center(child: Text('No crop rankings are available.')),
              )
            else
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: _rankings.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final crop = _rankings[index];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 17,
                              child: Text('#${crop.rank}'),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    crop.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Chip(
                                        label: Text(crop.categoryLabel),
                                        visualDensity: VisualDensity.compact,
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      GradeBadge(
                                        grade: crop.grade,
                                        percent: crop.suitabilityScore,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    crop.reason,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
