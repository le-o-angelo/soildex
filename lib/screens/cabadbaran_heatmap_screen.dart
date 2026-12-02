import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';

enum _HeatmapParameter { grade, ph, ec, moisture, temperature }

extension on _HeatmapParameter {
  String get label => switch (this) {
    _HeatmapParameter.grade => 'Overall Grade',
    _HeatmapParameter.ph => 'pH',
    _HeatmapParameter.ec => 'EC',
    _HeatmapParameter.moisture => 'Moisture',
    _HeatmapParameter.temperature => 'Temperature',
  };

  String get unit => switch (this) {
    _HeatmapParameter.grade => '%',
    _HeatmapParameter.ph => 'pH',
    _HeatmapParameter.ec => 'dS/m',
    _HeatmapParameter.moisture => '%',
    _HeatmapParameter.temperature => '°C',
  };

  double valueFor(HeatmapScan scan) => switch (this) {
    _HeatmapParameter.grade => scan.score ?? _gradeScore(scan.grade),
    _HeatmapParameter.ph => scan.ph,
    _HeatmapParameter.ec => scan.ec,
    _HeatmapParameter.moisture => scan.moisture,
    _HeatmapParameter.temperature => scan.temperature,
  };

  List<Color> get colorRamp => switch (this) {
    _HeatmapParameter.grade => const [
      Color(0xFFF2A69A),
      Color(0xFFF2CA68),
      Color(0xFF218C57),
    ],
    _HeatmapParameter.ph => const [
      Color(0xFFFFD1E5),
      Color(0xFFEC6CA8),
      Color(0xFFC2185B),
    ],
    _HeatmapParameter.ec => const [
      Color(0xFFC8EFE6),
      Color(0xFFF2BE4F),
      Color(0xFFD84315),
    ],
    _HeatmapParameter.moisture => const [
      Color(0xFFFFE7B3),
      Color(0xFF50BFC1),
      Color(0xFF006D77),
    ],
    _HeatmapParameter.temperature => const [
      Color(0xFFBBD8F4),
      Color(0xFFF2C15E),
      Color(0xFFD84315),
    ],
  };
}

class CabadbaranHeatmapScreen extends StatefulWidget {
  const CabadbaranHeatmapScreen({super.key});

  @override
  State<CabadbaranHeatmapScreen> createState() =>
      _CabadbaranHeatmapScreenState();
}

class _CabadbaranHeatmapScreenState extends State<CabadbaranHeatmapScreen> {
  static const LatLng _cabadbaranCenter = LatLng(9.1228, 125.5347);
  static const double _outerHeatRadiusMeters = 650;

  List<HeatmapScan> _scans = const [];
  _HeatmapParameter _selectedParameter = _HeatmapParameter.grade;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHeatmap();
  }

  Future<void> _loadHeatmap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final scans = await ApiService.instance.fetchCabadbaranHeatmap();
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

  List<double> get _parameterValues => [
    for (final scan in _scans)
      if (_selectedParameter.valueFor(scan).isFinite)
        _selectedParameter.valueFor(scan),
  ];

  double? get _minimumValue =>
      _parameterValues.isEmpty ? null : _parameterValues.reduce(_min);

  double? get _maximumValue =>
      _parameterValues.isEmpty ? null : _parameterValues.reduce(_max);

  double _normalizedValue(HeatmapScan scan) {
    final minimum = _minimumValue;
    final maximum = _maximumValue;
    if (minimum == null || maximum == null || minimum == maximum) {
      return 0.5;
    }
    return ((_selectedParameter.valueFor(scan) - minimum) / (maximum - minimum))
        .clamp(0, 1)
        .toDouble();
  }

  Color _colorFor(HeatmapScan scan) {
    final ramp = _selectedParameter.colorRamp;
    final value = _normalizedValue(scan);
    if (value <= 0.5) {
      return Color.lerp(ramp[0], ramp[1], value * 2) ?? ramp[0];
    }
    return Color.lerp(ramp[1], ramp[2], (value - 0.5) * 2) ?? ramp[2];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cabadbaran Heatmap'),
        actions: const [LogoutButton()],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Approved soil scans within 25 km',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<_HeatmapParameter>(
                        initialValue: _selectedParameter,
                        decoration: const InputDecoration(
                          labelText: 'Map parameter',
                          isDense: true,
                        ),
                        items: [
                          for (final parameter in _HeatmapParameter.values)
                            DropdownMenuItem(
                              value: parameter,
                              child: Text(parameter.label),
                            ),
                        ],
                        onChanged: (parameter) {
                          if (parameter != null) {
                            setState(() => _selectedParameter = parameter);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Refresh heatmap',
                      onPressed: _loadHeatmap,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  options: MapOptions(
                    initialCenter: _cabadbaranCenter,
                    initialZoom: 12,
                    onTap: (_, point) => _inspectHeatZone(point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.soildex',
                    ),
                    CircleLayer(
                      optimizeRadiusInMeters: true,
                      circles: [
                        for (final scan in _scans)
                          CircleMarker(
                            point: LatLng(scan.latitude, scan.longitude),
                            radius: _outerHeatRadiusMeters,
                            useRadiusInMeter: true,
                            color: _colorFor(scan).withValues(
                              alpha: 0.18 + _normalizedValue(scan) * 0.12,
                            ),
                          ),
                      ],
                    ),
                    CircleLayer(
                      optimizeRadiusInMeters: true,
                      circles: [
                        for (final scan in _scans)
                          CircleMarker(
                            point: LatLng(scan.latitude, scan.longitude),
                            radius: 240,
                            useRadiusInMeter: true,
                            color: _colorFor(scan).withValues(
                              alpha: 0.5 + _normalizedValue(scan) * 0.28,
                            ),
                            borderColor: _colorFor(scan).withValues(alpha: 0.8),
                            borderStrokeWidth: 1.5,
                          ),
                      ],
                    ),
                    ExpandableAttributionLayer(
                      expandedBuilder: (context) => const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('© OpenStreetMap contributors'),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: _HeatmapLegend(
                    parameter: _selectedParameter,
                    ramp: _selectedParameter.colorRamp,
                    minimum: _minimumValue,
                    maximum: _maximumValue,
                  ),
                ),
              ],
            ),
          ),
          if (_loading)
            const LinearProgressIndicator()
          else if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              actions: [
                TextButton(onPressed: _loadHeatmap, child: const Text('Retry')),
              ],
            )
          else
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _scans.isEmpty
                    ? 'No approved scans with coordinates in this area yet.'
                    : '${_scans.length} approved scan${_scans.length == 1 ? '' : 's'} mapped',
              ),
            ),
        ],
      ),
    );
  }

  void _inspectHeatZone(LatLng point) {
    HeatmapScan? nearest;
    var nearestDistance = double.infinity;
    const distance = Distance();
    for (final scan in _scans) {
      final scanLocation = LatLng(scan.latitude, scan.longitude);
      final meters = distance.as(LengthUnit.Meter, point, scanLocation);
      if (meters <= _outerHeatRadiusMeters && meters < nearestDistance) {
        nearest = scan;
        nearestDistance = meters;
      }
    }
    if (nearest != null) {
      _showScanDetails(nearest);
    }
  }

  void _showScanDetails(HeatmapScan scan) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: ListView(
            shrinkWrap: true,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Approved scan · Grade ${scan.grade}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close details',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                'Rating: ${_ratingLabel(scan)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text('pH: ${scan.ph}'),
              Text('EC: ${scan.ec} dS/m'),
              Text('Moisture: ${scan.moisture}%'),
              Text('Temperature: ${scan.temperature} °C'),
              if (scan.reviewedAt != null)
                Text('Reviewed ${formatScanDate(scan.reviewedAt!)}'),
              const SizedBox(height: 12),
              Text(
                'Review notes',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                scan.reviewNotes?.trim().isNotEmpty == true
                    ? scan.reviewNotes!
                    : 'No review notes were left.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _ratingLabel(HeatmapScan scan) {
    final score = scan.score;
    return score == null ? 'rating unavailable' : '${formatPercent(score)}%';
  }
}

class _HeatmapLegend extends StatelessWidget {
  const _HeatmapLegend({
    required this.parameter,
    required this.ramp,
    required this.minimum,
    required this.maximum,
  });

  final _HeatmapParameter parameter;
  final List<Color> ramp;
  final double? minimum;
  final double? maximum;

  @override
  Widget build(BuildContext context) {
    final minimumText = minimum == null ? '—' : _formatValue(minimum!);
    final maximumText = maximum == null ? '—' : _formatValue(maximum!);
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.94),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: SizedBox(
          width: 210,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                parameter.label,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Container(
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: LinearGradient(colors: ramp),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('$minimumText ${parameter.unit}'),
                  Text('$maximumText ${parameter.unit}'),
                ],
              ),
              if (minimum == null)
                Text(
                  'No readings',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatValue(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

double _gradeScore(String grade) => switch (grade.toUpperCase()) {
  'A' => 90,
  'B' => 80,
  'C' => 70,
  'D' => 60,
  'F' => 50,
  _ => 50,
};

double _min(double left, double right) => left < right ? left : right;

double _max(double left, double right) => left > right ? left : right;
