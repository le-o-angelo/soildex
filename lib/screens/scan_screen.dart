import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/mock_data.dart';
import '../services/api_service.dart';
import 'report_screen.dart';

/// Form that pretends to read a soil probe and a soil photo.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _phController = TextEditingController();
  final TextEditingController _ecController = TextEditingController();
  final TextEditingController _moistureController = TextEditingController();
  final TextEditingController _temperatureController = TextEditingController();

  // Null until the user picks a crop from the dropdown.
  String? _crop;

  bool _isSubmitting = false;

  // These switches stand in for a real Bluetooth probe and camera.
  bool _probeConnected = false;
  bool _photoCaptured = false;

  @override
  void dispose() {
    _phController.dispose();
    _ecController.dispose();
    _moistureController.dispose();
    _temperatureController.dispose();
    super.dispose();
  }

  Future<void> _runScan() async {
    if (_isSubmitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    if (!_probeConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Turn on BLE Probe Connected before running a scan.'),
        ),
      );
      return;
    }

    final crop = _crop;
    if (crop == null) {
      return;
    }

    final ph = double.parse(_phController.text.trim());
    final ec = double.parse(_ecController.text.trim());
    final moisture = double.parse(_moistureController.text.trim());
    final temperature = double.parse(_temperatureController.text.trim());

    setState(() => _isSubmitting = true);

    try {
      final response = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/rate-soil'),
            headers: ApiService.instance.authenticatedHeaders,
            body: jsonEncode({
              'ph': ph,
              'ec': ec,
              'moisture': moisture,
              'temperature': temperature,
              'plant': crop.toLowerCase(),
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (!mounted) {
        return;
      }

      if (response.statusCode != 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('API error (${response.statusCode}): ${response.body}'),
          ),
        );
        return;
      }

      final Map<String, dynamic> data =
          jsonDecode(response.body) as Map<String, dynamic>;

      if (data['error'] != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(data['error'].toString()),
          ),
        );
        return;
      }

      final String grade = (data['grade'] ?? 'N/A').toString();
      final String ratingPercent = (data['rating_percent'] ?? '').toString();
      final String generalGrade = (data['general_grade'] ?? 'N/A').toString();
      final String generalPercent =
          (data['general_rating_percent'] ?? '').toString();
      final String tip = (data['remediation_tip'] ??
              'Sensor readings look balanced within general ranges; maintain regular monitoring.')
          .toString();

      final String generalGradeDisplay = generalPercent.isNotEmpty
          ? '$generalGrade ($generalPercent%)'
          : generalGrade;

      final String cropGradeDisplay = ratingPercent.isNotEmpty
          ? '$grade ($ratingPercent%)'
          : grade;

      final String textureDisplay = _photoCaptured
          ? (moisture >= 50
              ? 'Moist fine-textured / loam-like (simulated)'
              : 'Drier coarse-textured / sandy-loam (simulated)')
          : 'Not captured';

      final scan = SoilScan(
        cropName: crop,
        scannedAt: DateTime.now(),
        ph: ph,
        ec: ec,
        moisture: moisture,
        temperature: temperature,
        generalGrade: generalGradeDisplay,
        cropRelativeGrade: cropGradeDisplay,
        visualSoilClass: textureDisplay,
        remediationTip: tip,
      );

      saveScan(scan);

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(
          builder: (context) => ReportScreen(scan: scan),
        ),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not reach backend at ${ApiConfig.baseUrl} ($e)'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('New Scan'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Type the probe readings, then run a practice diagnostic. The switches are simulated.',
                ),
                const SizedBox(height: 24),
                DropdownButtonFormField<String>(
                  initialValue: _crop,
                  decoration: const InputDecoration(
                    labelText: 'Target Crop',
                  ),
                  items: [
                    for (final crop in targetCrops)
                      DropdownMenuItem<String>(
                        value: crop,
                        child: Text(crop),
                      ),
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
                  decoration: const InputDecoration(
                    labelText: 'Soil pH',
                  ),
                  validator: (value) => _numberInRange(
                    value,
                    label: 'Soil pH',
                    min: 0,
                    max: 14,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _ecController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'EC (dS/m)',
                  ),
                  validator: (value) => _numberInRange(
                    value,
                    label: 'EC',
                    min: 0,
                    max: 20,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _moistureController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Moisture (%)',
                  ),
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
                // SwitchListTile is a label plus an on/off switch.
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('BLE Probe Connected'),
                  subtitle: const Text('Simulated. No Bluetooth radio is used.'),
                  value: _probeConnected,
                  onChanged: (value) {
                    setState(() => _probeConnected = value);
                  },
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
                  onPressed: _isSubmitting ? null : _runScan,
                  child: Text(_isSubmitting ? 'Scanning...' : 'Run Diagnostic Scan'),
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
