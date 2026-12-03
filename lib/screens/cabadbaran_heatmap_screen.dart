import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/crop_rankings_button.dart';
import '../widgets/map_zoom_controls.dart';
import '../widgets/soil_widgets.dart';

enum _HeatmapParameter { grade, temperature, ec, moisture, ph }

extension on _HeatmapParameter {
  String get label => switch (this) {
    _HeatmapParameter.grade => 'Overall Rating',
    _HeatmapParameter.ph => 'pH',
    _HeatmapParameter.ec => 'EC',
    _HeatmapParameter.moisture => 'Moisture %',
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
  const CabadbaranHeatmapScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<CabadbaranHeatmapScreen> createState() =>
      _CabadbaranHeatmapScreenState();
}

class _CabadbaranHeatmapScreenState extends State<CabadbaranHeatmapScreen> {
  static const LatLng _cabadbaranCenter = LatLng(9.1228, 125.5347);
  static const double _maxHeatRadiusMeters = 50;

  final MapController _mapController = MapController();
  List<HeatmapScan> _scans = const [];
  _HeatmapParameter _selectedParameter = _HeatmapParameter.grade;
  String? _selectedCropId;
  List<CropGroup> _cropGroups = const [];
  String? _cropCatalogError;
  String _selectedWindow = '12m';
  String? _selectedMonth;
  String? _selectedWeek;
  DateTime? _windowEnd;
  List<String> _weeksInSelectedMonth = const [];
  DateTime? _updatedAsOf;
  bool _loading = true;
  String? _error;
  int _heatmapRequestId = 0;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _loadHeatmap();
    _loadCropCatalog();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _zoomMap(double amount) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    final zoom = (camera.zoom + amount).clamp(3.0, 20.0).toDouble();
    _mapController.move(camera.center, zoom);
  }

  void _resetMap() {
    if (!_mapReady) return;
    _mapController.move(_cabadbaranCenter, 12);
  }

  Future<void> _loadCropCatalog() async {
    try {
      final catalog = await ApiService.instance.fetchCropCatalog();
      if (mounted) {
        setState(() => _cropGroups = catalog.groups);
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _cropCatalogError = error is ApiException
            ? error.message
            : error.toString();
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  CropOption? get _selectedCrop {
    return _cropOptionForId(_selectedCropId);
  }

  CropOption? _cropOptionForId(String? id) {
    if (id == null) {
      return null;
    }
    for (final group in _cropGroups) {
      for (final crop in group.crops) {
        if (crop.id == id) {
          return crop;
        }
      }
    }
    return null;
  }

  Future<void> _loadHeatmap() async {
    final requestId = ++_heatmapRequestId;
    final windowMonths = _selectedWindow == '6m' ? 6 : 12;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiService.instance.fetchCabadbaranHeatmap(
        preset: _selectedMonth == null && _selectedWeek == null
            ? _windowEnd == null
                  ? _selectedWindow
                  : null
            : null,
        startDate:
            _windowEnd == null ||
                _selectedMonth != null ||
                _selectedWeek != null
            ? null
            : _shiftMonths(_windowEnd!, -windowMonths),
        endDate: _selectedMonth != null || _selectedWeek != null
            ? null
            : _windowEnd,
        month: _selectedWeek == null ? _selectedMonth : null,
        week: _selectedWeek,
      );
      if (!mounted || requestId != _heatmapRequestId) {
        return;
      }
      setState(() {
        _scans = data.scans;
        _updatedAsOf = data.updatedAsOf;
        if (_selectedMonth != null && _selectedWeek == null) {
          _weeksInSelectedMonth = {
            for (final scan in data.scans)
              if (_timelineDate(scan) case final date?)
                if (_monthKey(date) == _selectedMonth) _isoWeekKey(date),
          }.toList()..sort((left, right) => right.compareTo(left));
        }
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _heatmapRequestId) {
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

  double _valueFor(HeatmapScan scan) {
    final cropId = _selectedCropId;
    if (cropId == null) {
      return _selectedParameter.valueFor(scan);
    }
    return scan.cropRatings[cropId]?.score ??
        scan.cropSuitability?.suitabilityScore ??
        _selectedParameter.valueFor(scan);
  }

  List<double> get _parameterValues => [
    for (final scan in _scans)
      if (_valueFor(scan).isFinite) _valueFor(scan),
  ];

  double? get _minimumValue => _parameterValues.isEmpty
      ? null
      : _selectedCropId != null
      ? 0
      : _parameterValues.reduce(_min);

  double? get _maximumValue => _parameterValues.isEmpty
      ? null
      : _selectedCropId != null
      ? 100
      : _parameterValues.reduce(_max);

  double _normalizedValue(HeatmapScan scan) {
    final minimum = _minimumValue;
    final maximum = _maximumValue;
    if (minimum == null || maximum == null || minimum == maximum) {
      return 0.5;
    }
    return ((_valueFor(scan) - minimum) / (maximum - minimum))
        .clamp(0, 1)
        .toDouble();
  }

  DateTime? _timelineDate(HeatmapScan scan) =>
      scan.reviewedAt ?? scan.createdAt;

  String _monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  String _monthLabel(String key) {
    final parts = key.split('-');
    final date = DateTime(int.parse(parts[0]), int.parse(parts[1]));
    return '${_monthNames[date.month - 1]} ${date.year}';
  }

  List<String> get _availableMonths {
    final months = <String>{
      for (final scan in _scans)
        if (_timelineDate(scan) case final date?) _monthKey(date),
    }.toList()..sort((left, right) => right.compareTo(left));
    if (_selectedMonth != null && !months.contains(_selectedMonth)) {
      months.insert(0, _selectedMonth!);
    }
    return months;
  }

  List<String> get _availableWeeks {
    if (_selectedMonth == null) return const [];
    final weeks = [..._weeksInSelectedMonth];
    if (_selectedWeek != null && !weeks.contains(_selectedWeek)) {
      weeks.insert(0, _selectedWeek!);
    }
    return weeks;
  }

  Future<void> _selectWindow(String? window) async {
    if (window == null) return;
    setState(() {
      _selectedWindow = window;
      _selectedMonth = null;
      _selectedWeek = null;
      _windowEnd = null;
      _weeksInSelectedMonth = const [];
    });
    await _loadHeatmap();
  }

  Future<void> _selectMonth(String month) async {
    setState(() {
      _selectedMonth = month;
      _selectedWeek = null;
      _windowEnd = null;
      _weeksInSelectedMonth = const [];
    });
    await _loadHeatmap();
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final initialDate = _selectedMonth == null
        ? now
        : DateTime(
            int.parse(_selectedMonth!.substring(0, 4)),
            int.parse(_selectedMonth!.substring(5, 7)),
          );
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate.isAfter(now) ? now : initialDate,
      firstDate: DateTime(2000),
      lastDate: now,
      helpText: 'Choose a date in the month to view',
    );
    if (picked == null || !mounted) return;
    await _selectMonth(_monthKey(picked));
  }

  Future<void> _selectWeek(String? week) async {
    setState(() {
      _selectedWeek = week?.isEmpty == true ? null : week;
      _windowEnd = null;
    });
    await _loadHeatmap();
  }

  bool get _showPeriodStepper =>
      _selectedWindow != 'all' ||
      _selectedMonth != null ||
      _selectedWeek != null;

  bool get _canStepForward {
    final currentMonth = _monthKey(DateTime.now().toUtc());
    if (_selectedWeek != null) {
      return _selectedWeek!.compareTo(_isoWeekKey(DateTime.now().toUtc())) < 0;
    }
    if (_selectedMonth != null) {
      return _selectedMonth!.compareTo(currentMonth) < 0;
    }
    final windowEnd = _windowEnd;
    return windowEnd != null && windowEnd.isBefore(DateTime.now().toUtc());
  }

  Future<void> _stepPeriod(int direction) async {
    if (direction > 0 && !_canStepForward) return;

    if (_selectedWeek case final week?) {
      final parts = week.split('-W');
      final firstDay = DateTime.utc(int.parse(parts[0]), 1, 4);
      final firstMonday = firstDay.subtract(
        Duration(days: firstDay.weekday - 1),
      );
      final nextWeek = firstMonday.add(
        Duration(days: (int.parse(parts[1]) - 1 + direction) * 7),
      );
      setState(() {
        _selectedWeek = _isoWeekKey(nextWeek);
        _selectedMonth = _monthKey(nextWeek);
        _weeksInSelectedMonth = const [];
      });
    } else if (_selectedMonth case final month?) {
      final date = DateTime.utc(
        int.parse(month.substring(0, 4)),
        int.parse(month.substring(5, 7)),
      );
      final nextMonth = _shiftMonths(date, direction);
      setState(() => _selectedMonth = _monthKey(nextMonth));
    } else {
      final now = DateTime.now().toUtc();
      final currentEnd = _windowEnd ?? now;
      final nextEnd = _shiftMonths(currentEnd, direction);
      setState(() => _windowEnd = nextEnd.isAfter(now) ? now : nextEnd);
    }
    await _loadHeatmap();
  }

  List<Color> get _activeRamp => _selectedCropId == null
      ? _selectedParameter.colorRamp
      : const [Color(0xFFC62828), Color(0xFFFFB300), Color(0xFF168447)];

  Color _colorFor(HeatmapScan scan) {
    final ramp = _activeRamp;
    final value = _normalizedValue(scan);
    if (value <= 0.5) {
      return Color.lerp(ramp[0], ramp[1], value * 2) ?? ramp[0];
    }
    return Color.lerp(ramp[1], ramp[2], (value - 0.5) * 2) ?? ramp[2];
  }

  String _metadataTimestamp(DateTime value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${value.day} ${months[value.month - 1]} ${value.year} · '
        '${value.hour.toString().padLeft(2, '0')}:'
        '${value.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final selectedCrop = _selectedCrop;
    final map = Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _cabadbaranCenter,
            initialZoom: 12,
            minZoom: 3,
            maxZoom: 20,
            interactionOptions: InteractionOptions(
              flags: widget.embedded
                  ? InteractiveFlag.drag |
                        InteractiveFlag.flingAnimation |
                        InteractiveFlag.pinchZoom |
                        InteractiveFlag.doubleTapZoom
                  : InteractiveFlag.all & ~InteractiveFlag.scrollWheelZoom,
            ),
            onMapReady: () {
              if (mounted) setState(() => _mapReady = true);
            },
            onTap: (_, point) => _inspectHeatZone(point),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.soildex',
            ),
            CircleLayer(
              optimizeRadiusInMeters: true,
              circles: [
                for (final scan in _scans)
                  CircleMarker(
                    point: LatLng(scan.latitude, scan.longitude),
                    radius: _maxHeatRadiusMeters,
                    useRadiusInMeter: true,
                    color: _colorFor(scan)
                        .withValues(alpha: 0.5 + _normalizedValue(scan) * 0.28),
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
          top: 10,
          left: 10,
          child: _HeatmapLegend(
            label: selectedCrop == null
                ? _selectedParameter.label
                : '${selectedCrop.name} Suitability',
            unit: _selectedCropId == null ? _selectedParameter.unit : '%',
            ramp: _activeRamp,
            minimum: _minimumValue,
            maximum: _maximumValue,
          ),
        ),
        Positioned(
          top: 100,
          right: 10,
          child: MapZoomControls(
            onZoomIn: () => _zoomMap(1),
            onZoomOut: () => _zoomMap(-1),
            onReset: _resetMap,
          ),
        ),
      ],
    );
    final mapStatus = _loading
        ? const LinearProgressIndicator()
        : _error != null
        ? MaterialBanner(
            content: Text(_error!),
            actions: [
              TextButton(onPressed: _loadHeatmap, child: const Text('Retry')),
            ],
          )
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _scans.isEmpty
                  ? 'No approved scans with coordinates in this area yet.'
                  : '${_scans.length} approved scan${_scans.length == 1 ? '' : 's'} mapped',
            ),
          );
    final controls = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Cabadbaran City Soil Heatmap',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Refresh heatmap',
                onPressed: _loading ? null : _loadHeatmap,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          Text(
            'Updated: ${_updatedAsOf == null ? '—' : _metadataTimestamp(_updatedAsOf!)} · Tap a point for details',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final compact = width < 640;
              final timeWidth = width < 360
                  ? width
                  : compact
                  ? ((width - 8) / 2).clamp(160.0, 220.0).toDouble()
                  : ((width - 96) / 3).clamp(160.0, 220.0).toDouble();
              final analysisWidth = compact
                  ? width
                  : ((width - 8) / 2).clamp(280.0, 360.0).toDouble();
              const stepperWidth = 80.0;
              Widget dropdownText(String text) =>
                  Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
              final timelineControls = Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: timeWidth,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedWindow,
                      decoration: const InputDecoration(
                        labelText: 'Timeline',
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '12m',
                          child: dropdownText('Last 12 months'),
                        ),
                        DropdownMenuItem(
                          value: '6m',
                          child: dropdownText('Last 6 months'),
                        ),
                        DropdownMenuItem(
                          value: 'all',
                          child: dropdownText('All time'),
                        ),
                      ],
                      onChanged: _selectWindow,
                    ),
                  ),
                  SizedBox(
                    width: timeWidth,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      key: ValueKey(_selectedMonth ?? ''),
                      initialValue: _selectedMonth ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Month',
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: dropdownText('All months'),
                        ),
                        for (final month in _availableMonths)
                          DropdownMenuItem(
                            value: month,
                            child: dropdownText(_monthLabel(month)),
                          ),
                        DropdownMenuItem(
                          value: '__choose_month__',
                          child: dropdownText('Choose another month…'),
                        ),
                      ],
                      onChanged: (month) {
                        if (month == null) return;
                        if (month == '__choose_month__') {
                          _pickMonth();
                        } else if (month.isEmpty) {
                          _selectWindow(_selectedWindow);
                        } else {
                          _selectMonth(month);
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: timeWidth,
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _selectedWeek ?? '',
                            decoration: const InputDecoration(
                              labelText: 'Week',
                              isDense: true,
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: dropdownText('All weeks'),
                              ),
                              for (final week in _availableWeeks)
                                DropdownMenuItem(
                                  value: week,
                                  child: dropdownText(_weekLabel(week)),
                                ),
                            ],
                            onChanged: _selectedMonth == null
                                ? null
                                : _selectWeek,
                          ),
                        ),
                        if (_showPeriodStepper)
                          SizedBox(
                            width: stepperWidth,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: 'Previous period',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _stepPeriod(-1),
                                  icon: const Icon(Icons.chevron_left),
                                ),
                                IconButton(
                                  tooltip: 'Next period',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _canStepForward
                                      ? () => _stepPeriod(1)
                                      : null,
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
              final analysisAndCropControls = Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: analysisWidth,
                    child: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<_HeatmapParameter>(
                            isExpanded: true,
                            initialValue: _selectedParameter,
                            decoration: const InputDecoration(
                              labelText: 'Map parameter',
                              isDense: true,
                            ),
                            items: [
                              for (final parameter in _HeatmapParameter.values)
                                DropdownMenuItem(
                                  value: parameter,
                                  child: dropdownText(parameter.label),
                                ),
                            ],
                            onChanged: (parameter) {
                              if (parameter != null) {
                                setState(() => _selectedParameter = parameter);
                              }
                            },
                          ),
                        ),
                        const SoilParameterHelpButton(),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: analysisWidth,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedCropId ?? '',
                      decoration: const InputDecoration(
                        labelText: 'Filter by Plant',
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: dropdownText('None (General Soil Rating)'),
                        ),
                        for (final group in _cropGroups) ...[
                          DropdownMenuItem(
                            value: '__group_${group.plantCategory}',
                            enabled: false,
                            child: Text(
                              group.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          for (final crop in group.crops)
                            DropdownMenuItem(
                              value: crop.id,
                              child: dropdownText(crop.name),
                            ),
                        ],
                      ],
                      onChanged: (cropId) {
                        setState(
                          () => _selectedCropId =
                              cropId == null || cropId.isEmpty ? null : cropId,
                        );
                      },
                    ),
                  ),
                  if (_cropCatalogError != null)
                    SizedBox(
                      width: width,
                      child: Text(
                        'Crop filters unavailable: $_cropCatalogError',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  timelineControls,
                  const SizedBox(height: 8),
                  analysisAndCropControls,
                ],
              );
            },
          ),
        ],
      ),
    );

    if (widget.embedded) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            controls,
            SizedBox(height: 400, child: map),
            mapStatus,
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cabadbaran Heatmap'),
        actions: const [LogoutButton()],
      ),
      body: Column(
        children: [
          controls,
          Expanded(child: map),
          mapStatus,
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
      if (meters <= _maxHeatRadiusMeters && meters < nearestDistance) {
        nearest = scan;
        nearestDistance = meters;
      }
    }
    if (nearest != null) {
      _showScanDetails(nearest);
    }
  }

  void _showScanDetails(HeatmapScan scan) {
    var selectedCropId = _selectedCropId ?? '';
    Future<List<CropRanking>>? legacyRankingsFuture;
    if (selectedCropId.isNotEmpty && scan.cropRatings.isEmpty) {
      legacyRankingsFuture = ApiService.instance.fetchCropRankings(scan.id);
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final selectedCrop = _cropOptionForId(selectedCropId);
          final selectedRating = scan.cropRatings[selectedCropId];
          final rankings = rankCropRatings(scan.cropRatings);
          CropRanking? selectedRanking;
          for (final ranking in rankings) {
            if (ranking.cropId == selectedCropId) {
              selectedRanking = ranking;
              break;
            }
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: ListView(
                shrinkWrap: true,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          selectedCrop == null
                              ? 'Approved scan · Grade ${scan.overallGrade ?? scan.grade}'
                              : 'Approved scan · ${selectedCrop.name}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  DropdownButtonFormField<String>(
                    key: ValueKey(selectedCropId),
                    isExpanded: true,
                    initialValue: selectedCropId,
                    decoration: const InputDecoration(
                      labelText: 'Filter details by plant',
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('None (General Soil Rating)'),
                      ),
                      for (final group in _cropGroups) ...[
                        DropdownMenuItem(
                          value: '__group_${group.plantCategory}',
                          enabled: false,
                          child: Text(
                            group.label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        for (final crop in group.crops)
                          DropdownMenuItem(
                            value: crop.id,
                            child: Text(
                              crop.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ],
                    onChanged: (value) {
                      if (value == null || value.startsWith('__group_')) {
                        return;
                      }
                      setModalState(() {
                        selectedCropId = value;
                        if (selectedCropId.isNotEmpty &&
                            scan.cropRatings.isEmpty) {
                          legacyRankingsFuture ??= ApiService.instance
                              .fetchCropRankings(scan.id);
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  if (selectedCrop == null)
                    Text(
                      'Overall rating: ${_ratingLabel(scan.overallScore ?? scan.score)} · '
                      '${scan.overallGrade ?? scan.grade}',
                      style: Theme.of(context).textTheme.titleMedium,
                    )
                  else if (selectedRating != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Suitability: ${_ratingLabel(selectedRating.score)} · '
                          'Grade ${selectedRating.grade}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(selectedRating.summary),
                        if (selectedRanking != null)
                          Text(
                            'Rank #${selectedRanking.rank} of ${rankings.length} crops',
                          ),
                      ],
                    )
                  else if (legacyRankingsFuture != null)
                    FutureBuilder<List<CropRanking>>(
                      future: legacyRankingsFuture,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Could not load crop rating: ${snapshot.error}',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  setModalState(() {
                                    legacyRankingsFuture = ApiService.instance
                                        .fetchCropRankings(scan.id);
                                  });
                                },
                                icon: const Icon(Icons.refresh),
                                label: const Text('Try again'),
                              ),
                            ],
                          );
                        }
                        if (!snapshot.hasData) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: LinearProgressIndicator(),
                          );
                        }
                        for (final ranking in snapshot.data!) {
                          if (ranking.cropId == selectedCropId) {
                            return Text(
                              'Suitability: ${_ratingLabel(ranking.suitabilityScore)} · '
                              'Grade ${ranking.grade} · Rank #${ranking.rank}',
                            );
                          }
                        }
                        return const Text('Crop rating is unavailable.');
                      },
                    )
                  else
                    const Text('Crop rating is unavailable.'),
                  const SizedBox(height: 12),
                  Text('pH: ${scan.ph}'),
                  Text('EC: ${scan.ec} dS/m'),
                  Text('Moisture: ${scan.moisture}%'),
                  Text('Temperature: ${scan.temperature} °C'),
                  if (scan.createdAt != null)
                    Text('Recorded ${formatScanDateTime(scan.createdAt!)}'),
                  if (scan.reviewedAt != null)
                    Text('Reviewed ${formatScanDateTime(scan.reviewedAt!)}'),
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
                  const SizedBox(height: 16),
                  CropRankingsButton(
                    scanId: scan.id,
                    cropRatings: scan.cropRatings,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _ratingLabel(double? score) {
    return score == null ? 'rating unavailable' : '${formatPercent(score)}%';
  }
}

DateTime _shiftMonths(DateTime value, int months) {
  final monthIndex = value.year * 12 + value.month - 1 + months;
  final year = monthIndex ~/ 12;
  final month = monthIndex % 12 + 1;
  final lastDay = DateTime.utc(year, month + 1, 0).day;
  return DateTime.utc(
    year,
    month,
    value.day > lastDay ? lastDay : value.day,
    value.hour,
    value.minute,
    value.second,
    value.millisecond,
    value.microsecond,
  );
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _isoWeekKey(DateTime value) {
  final date = DateTime.utc(value.year, value.month, value.day);
  final thursday = date.add(Duration(days: 4 - date.weekday));
  final weekYear = thursday.year;
  final firstThursday = DateTime.utc(weekYear, 1, 4);
  final firstWeekThursday = firstThursday.add(
    Duration(days: 4 - firstThursday.weekday),
  );
  final week = 1 + thursday.difference(firstWeekThursday).inDays ~/ 7;
  return '$weekYear-W${week.toString().padLeft(2, '0')}';
}

String _weekLabel(String key) {
  final weekNumber = key.substring(key.indexOf('W') + 1);
  return 'Week $weekNumber';
}

class _HeatmapLegend extends StatelessWidget {
  const _HeatmapLegend({
    required this.label,
    required this.unit,
    required this.ramp,
    required this.minimum,
    required this.maximum,
  });

  final String label;
  final String unit;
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: SizedBox(
          width: 180,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 5),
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
                  Text(
                    '$minimumText $unit',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '$maximumText $unit',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
