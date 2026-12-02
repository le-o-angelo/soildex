import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/mock_data.dart';
import '../services/api_service.dart';
import '../services/ble_soil_probe_source.dart';
import '../services/manual_soil_probe_source.dart';
import 'report_screen.dart';

/// Form that pretends to read a soil probe and a soil photo.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  static const LatLng _cabadbaranCenter = LatLng(9.1228, 125.5347);

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _phController = TextEditingController();
  final TextEditingController _ecController = TextEditingController();
  final TextEditingController _moistureController = TextEditingController();
  final TextEditingController _temperatureController = TextEditingController();
  final TextEditingController _latitudeController = TextEditingController();
  final TextEditingController _longitudeController = TextEditingController();
  final MapController _mapController = MapController();
  final ManualSoilProbeSource _manualProbeSource = ManualSoilProbeSource();

  // Null until the user picks a crop from the dropdown.
  String? _crop;

  bool _isSubmitting = false;
  bool _submitForReview = false;
  bool _mapReady = false;
  LatLng? _selectedLocation;

  // The camera is still simulated; all readings currently come from manual entry.
  bool _photoCaptured = false;

  @override
  void dispose() {
    _phController.dispose();
    _ecController.dispose();
    _moistureController.dispose();
    _temperatureController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    _mapController.dispose();
    unawaited(_manualProbeSource.dispose());
    super.dispose();
  }

  double? _coordinateValue(
    String value, {
    required double min,
    required double max,
  }) {
    final parsed = double.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
      return null;
    }
    return parsed;
  }

  bool get _hasValidCoordinates {
    return _coordinateValue(_latitudeController.text, min: -90, max: 90) !=
            null &&
        _coordinateValue(_longitudeController.text, min: -180, max: 180) !=
            null;
  }

  void _onCoordinatesChanged() {
    final latitude = _coordinateValue(
      _latitudeController.text,
      min: -90,
      max: 90,
    );
    final longitude = _coordinateValue(
      _longitudeController.text,
      min: -180,
      max: 180,
    );
    final location = latitude == null || longitude == null
        ? null
        : LatLng(latitude, longitude);
    setState(() => _selectedLocation = location);
    if (location != null && _mapReady) {
      _mapController.move(location, 14);
    }
  }

  void _onMapTap(TapPosition _, LatLng location) {
    final latitude = location.latitude.toStringAsFixed(6);
    final longitude = location.longitude.toStringAsFixed(6);
    setState(() {
      _latitudeController.text = latitude;
      _longitudeController.text = longitude;
      _selectedLocation = location;
    });
  }

  String? _coordinateValidator(
    String? value, {
    required String label,
    required double min,
    required double max,
  }) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return null;
    }
    final parsed = double.tryParse(text);
    if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
      return '$label must be between $min and $max.';
    }
    return null;
  }

  Future<void> _runScan() async {
    if (_isSubmitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final crop = _crop;
    if (crop == null) {
      return;
    }
    if (_submitForReview && !_hasValidCoordinates) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add valid latitude and longitude coordinates before submitting for expert evaluation.',
          ),
        ),
      );
      return;
    }

    final reading = _manualProbeSource.submitReading(
      ph: double.parse(_phController.text.trim()),
      ec: double.parse(_ecController.text.trim()),
      moisture: double.parse(_moistureController.text.trim()),
      temperature: double.parse(_temperatureController.text.trim()),
      latitude: _coordinateValue(_latitudeController.text, min: -90, max: 90),
      longitude: _coordinateValue(
        _longitudeController.text,
        min: -180,
        max: 180,
      ),
    );

    setState(() => _isSubmitting = true);

    try {
      final data = await ApiService.instance.rateSoil(
        reading: reading,
        plantKey: crop.toLowerCase(),
        submitForReview: _submitForReview,
      );

      if (!mounted) {
        return;
      }

      final String grade = (data['grade'] ?? 'N/A').toString();
      final String ratingPercent = (data['rating_percent'] ?? '').toString();
      final String generalGrade = (data['general_grade'] ?? 'N/A').toString();
      final String generalPercent = (data['general_rating_percent'] ?? '')
          .toString();
      final String tip =
          (data['remediation_tip'] ??
                  'Sensor readings look balanced within general ranges; maintain regular monitoring.')
              .toString();

      final String generalGradeDisplay = generalPercent.isNotEmpty
          ? '$generalGrade ($generalPercent%)'
          : generalGrade;

      final String cropGradeDisplay = ratingPercent.isNotEmpty
          ? '$grade ($ratingPercent%)'
          : grade;

      final String textureDisplay = _photoCaptured
          ? (reading.moisture >= 50
                ? 'Moist fine-textured / loam-like (simulated)'
                : 'Drier coarse-textured / sandy-loam (simulated)')
          : 'Not captured';

      final scan = SoilScan(
        cropName: crop,
        scannedAt: reading.capturedAt,
        ph: reading.ph,
        ec: reading.ec,
        moisture: reading.moisture,
        temperature: reading.temperature,
        generalGrade: generalGradeDisplay,
        cropRelativeGrade: cropGradeDisplay,
        visualSoilClass: textureDisplay,
        remediationTip: tip,
      );

      saveScan(scan);

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (context) => ReportScreen(scan: scan)),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not submit scan: $e')));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New Scan')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Enter the soil readings, then choose whether to save them privately or submit them for expert review.',
                ),
                const SizedBox(height: 24),
                DropdownButtonFormField<String>(
                  initialValue: _crop,
                  decoration: const InputDecoration(labelText: 'Target Crop'),
                  items: [
                    for (final crop in targetCrops)
                      DropdownMenuItem<String>(value: crop, child: Text(crop)),
                  ],
                  onChanged: (value) {
                    setState(() => _crop = value);
                  },
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Choose a target crop.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Soil pH'),
                  validator: (value) =>
                      _numberInRange(value, label: 'Soil pH', min: 0, max: 14),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _ecController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'EC (dS/m)'),
                  validator: (value) =>
                      _numberInRange(value, label: 'EC', min: 0, max: 20),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _moistureController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(labelText: 'Moisture (%)'),
                  validator: (value) => _numberInRange(
                    value,
                    label: 'Moisture',
                    min: 0,
                    max: 100,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _temperatureController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Temperature (°C)',
                  ),
                  validator: (value) => _numberInRange(
                    value,
                    label: 'Temperature',
                    min: -10,
                    max: 60,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Pinpoint the scan location',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _latitudeController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Latitude',
                          hintText: '9.1228',
                        ),
                        onChanged: (_) => _onCoordinatesChanged(),
                        validator: (value) => _coordinateValidator(
                          value,
                          label: 'Latitude',
                          min: -90,
                          max: 90,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _longitudeController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Longitude',
                          hintText: '125.5347',
                        ),
                        onChanged: (_) => _onCoordinatesChanged(),
                        validator: (value) => _coordinateValidator(
                          value,
                          label: 'Longitude',
                          min: -180,
                          max: 180,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 280,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: _cabadbaranCenter,
                        initialZoom: 12,
                        onMapReady: () {
                          _mapReady = true;
                        },
                        onTap: _onMapTap,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.example.soildex',
                        ),
                        if (_selectedLocation case final location?)
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: location,
                                width: 40,
                                height: 48,
                                child: const Icon(
                                  Icons.location_on,
                                  size: 40,
                                  color: Colors.red,
                                ),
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
                  ),
                ),
                const SizedBox(height: 8),
                const Text('Tap the map to set or move the location pin.'),
                const SizedBox(height: 16),
                Text(
                  'Where should this reading go?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Save to My Logs Only'),
                      selected: !_submitForReview,
                      onSelected: (_) {
                        setState(() => _submitForReview = false);
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Submit for Expert Evaluation'),
                      selected: _submitForReview,
                      onSelected: (_) {
                        setState(() => _submitForReview = true);
                      },
                    ),
                  ],
                ),
                if (_submitForReview && !_hasValidCoordinates) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Expert evaluation requires both valid coordinates. Enter them above or tap the map.',
                    style: TextStyle(color: Colors.red),
                  ),
                ],
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bluetooth_disabled_outlined),
                  title: const Text('Manual entry active'),
                  subtitle: const Text(BleSoilProbeSource.unavailableMessage),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Soil Photo Captured'),
                  subtitle: const Text(
                    'Simulated. Texture is guessed from moisture when this is on.',
                  ),
                  value: _photoCaptured,
                  onChanged: (value) {
                    setState(() => _photoCaptured = value);
                  },
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed:
                      _isSubmitting ||
                          (_submitForReview && !_hasValidCoordinates)
                      ? null
                      : _runScan,
                  child: Text(
                    _isSubmitting ? 'Scanning...' : 'Run Diagnostic Scan',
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

/// Checks that [value] is a number inside [min] and [max].
String? _numberInRange(
  String? value, {
  required String label,
  required double min,
  required double max,
}) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) {
    return 'Enter $label.';
  }
  final parsed = double.tryParse(text);
  if (parsed == null) {
    return '$label must be a number.';
  }
  if (parsed < min || parsed > max) {
    return '$label must be between $min and $max.';
  }
  return null;
}
