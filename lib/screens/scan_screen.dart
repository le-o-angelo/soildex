import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/mock_data.dart';
import '../models/soil_sample_reading.dart';
import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../services/ble_soil_probe_source.dart';
import '../services/manual_soil_probe_source.dart';
import '../services/soil_probe_source.dart';
import '../widgets/map_zoom_controls.dart';
import '../widgets/soil_widgets.dart';
import 'report_screen.dart';

enum _ScanInputMode { manual, bleProbe }

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen>
    with SingleTickerProviderStateMixin {
  static const LatLng _cabadbaranCenter = LatLng(9.1228, 125.5347);
  static const double _minimumMapZoom = 3;
  static const double _maximumMapZoom = 19;
  static const double _initialMapZoom = 12;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController _phController = TextEditingController();
  final TextEditingController _ecController = TextEditingController();
  final TextEditingController _moistureController = TextEditingController();
  final TextEditingController _temperatureController = TextEditingController();
  final TextEditingController _latitudeController = TextEditingController();
  final TextEditingController _longitudeController = TextEditingController();
  final MapController _mapController = MapController();
  final ManualSoilProbeSource _manualProbeSource = ManualSoilProbeSource();
  final BleSoilProbeSource _bleProbeSource = BleSoilProbeSource();
  late final AnimationController _mapAnimationController;

  late final StreamSubscription<ProbeConnectionState> _bleStateSubscription;
  late final StreamSubscription<SoilSampleReading> _bleReadingSubscription;

  static const String _soilOnlyCropId = 'soil_only';
  String _selectedCropId = _soilOnlyCropId;
  List<CropGroup> _cropGroups = const [];
  bool _cropCatalogLoading = true;
  String? _cropCatalogError;

  _ScanInputMode _inputMode = _ScanInputMode.manual;
  ProbeConnectionState _bleConnectionState = ProbeConnectionState.unavailable;
  SoilSampleReading? _latestBleReading;
  bool _isSubmitting = false;
  bool _mapReady = false;
  bool _mapPanEnabled = false;
  bool _gpsLoading = false;
  LatLng? _selectedLocation;
  LatLng _animationStartCenter = _cabadbaranCenter;
  LatLng _animationTargetCenter = _cabadbaranCenter;
  double _animationStartZoom = _initialMapZoom;
  double _animationTargetZoom = _initialMapZoom;
  String _gpsStatus = 'Location is used only when available.';
  String? _bleError;

  // The camera is still simulated; all readings currently come from manual entry.
  bool _photoCaptured = false;

  @override
  void initState() {
    super.initState();
    _mapAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(_animateMapCamera);
    _bleStateSubscription = _bleProbeSource.connectionState.listen((state) {
      if (mounted) {
        setState(() => _bleConnectionState = state);
      }
    });
    _bleReadingSubscription = _bleProbeSource.readings.listen(
      _applyBleReading,
      onError: (Object error) {
        if (mounted) {
          setState(
            () => _bleError = 'Could not read from the BLE probe: $error',
          );
        }
      },
    );
    _loadCropCatalog();
  }

  Future<void> _loadCropCatalog() async {
    if (mounted && !_cropCatalogLoading) {
      setState(() {
        _cropCatalogLoading = true;
        _cropCatalogError = null;
      });
    }
    try {
      final catalog = await ApiService.instance.fetchCropCatalog();
      if (mounted) {
        setState(() {
          _cropGroups = catalog.groups;
          _cropCatalogLoading = false;
        });
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _cropCatalogError = error is ApiException
            ? error.message
            : error.toString();
        _cropCatalogLoading = false;
      });
      if (error is ApiException && error.statusCode == 401) {
        await logOut(context);
      }
    }
  }

  CropOption? get _selectedCrop {
    if (_selectedCropId == _soilOnlyCropId) {
      return null;
    }
    for (final group in _cropGroups) {
      for (final crop in group.crops) {
        if (crop.id == _selectedCropId) {
          return crop;
        }
      }
    }
    return null;
  }

  @override
  void dispose() {
    _phController.dispose();
    _ecController.dispose();
    _moistureController.dispose();
    _temperatureController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    _mapAnimationController.dispose();
    _mapController.dispose();
    unawaited(_bleStateSubscription.cancel());
    unawaited(_bleReadingSubscription.cancel());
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
      _mapController.move(location, _mapController.camera.zoom);
    }
  }

  void _onMapTap(TapPosition _, LatLng location) {
    _setPinLocation(location);
  }

  void _onMapPositionChanged(MapCamera camera, bool hasGesture) {
    if (_mapPanEnabled && hasGesture) {
      _setPinLocation(camera.center);
    }
  }

  void _setPinLocation(LatLng location) {
    final latitude = location.latitude.toStringAsFixed(6);
    final longitude = location.longitude.toStringAsFixed(6);
    if (_latitudeController.text == latitude &&
        _longitudeController.text == longitude &&
        _selectedLocation != null) {
      return;
    }
    setState(() {
      _latitudeController.text = latitude;
      _longitudeController.text = longitude;
      _selectedLocation = location;
    });
  }

  void _animateMapCamera() {
    if (!_mapReady) return;
    final progress = Curves.easeOutCubic.transform(
      _mapAnimationController.value,
    );
    final center = LatLng(
      _animationStartCenter.latitude +
          (_animationTargetCenter.latitude - _animationStartCenter.latitude) *
              progress,
      _animationStartCenter.longitude +
          (_animationTargetCenter.longitude - _animationStartCenter.longitude) *
              progress,
    );
    final zoom =
        _animationStartZoom +
        (_animationTargetZoom - _animationStartZoom) * progress;
    _mapController.move(center, zoom);
  }

  void _animateMapTo({required LatLng center, required double zoom}) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    _animationStartCenter = camera.center;
    _animationTargetCenter = center;
    _animationStartZoom = camera.zoom;
    _animationTargetZoom = zoom
        .clamp(_minimumMapZoom, _maximumMapZoom)
        .toDouble();
    _mapAnimationController
      ..stop()
      ..reset()
      ..forward();
  }

  void _zoomMap(double amount) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    _animateMapTo(
      center: camera.center,
      zoom: (camera.zoom + amount)
          .clamp(_minimumMapZoom, _maximumMapZoom)
          .toDouble(),
    );
  }

  void _resetMapView() {
    _animateMapTo(
      center: _selectedLocation ?? _cabadbaranCenter,
      zoom: _initialMapZoom,
    );
  }

  Future<void> _selectInputMode(_ScanInputMode mode) async {
    setState(() {
      _inputMode = mode;
      _bleError = null;
    });
    if (mode == _ScanInputMode.bleProbe) {
      await _connectBleProbeAndLocate();
    }
  }

  Future<void> _connectBleProbeAndLocate() async {
    try {
      await _bleProbeSource.connect();
    } on UnsupportedError catch (error) {
      if (mounted) {
        setState(() {
          _bleConnectionState = ProbeConnectionState.unavailable;
          _bleError =
              error.message?.toString() ??
              BleSoilProbeSource.unavailableMessage;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _bleError = 'Could not connect to the BLE probe: $error',
        );
      }
    }
    await _fetchCurrentLocation();
  }

  Future<void> _fetchCurrentLocation() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _gpsLoading = true;
      _gpsStatus = 'Getting your current location…';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _setGpsStatus(
          'Location services are off. Turn them on to use your current location.',
        );
        await _showLocationSettingsPrompt(
          title: 'Turn on location services',
          message: 'Enable device location services to place the scan pin at your current position.',
          actionLabel: 'Open location settings',
          openLocationSettings: true,
        );
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        _setGpsStatus(
          'Location permission is blocked. Enable it in app or browser settings.',
        );
        await _showLocationSettingsPrompt(
          title: 'Allow location access',
          message: 'SoilDex needs location access to place the scan pin. You can grant permission in app or browser settings.',
          actionLabel: 'Open app settings',
        );
        return;
      }
      if (permission == LocationPermission.denied) {
        _setGpsStatus(
          'Location permission was denied. Grant access in app or browser settings to use GPS.',
        );
        await _showLocationSettingsPrompt(
          title: 'Location permission needed',
          message: 'Allow location access to fill in the scan coordinates automatically. You can still enter coordinates manually.',
          actionLabel: 'Open app settings',
        );
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) {
        return;
      }
      final location = LatLng(position.latitude, position.longitude);
      _setPinLocation(location);
      setState(() {
        _gpsStatus = 'GPS location added to the map and coordinates.';
      });
      if (_mapReady) {
        _animateMapTo(center: location, zoom: _mapController.camera.zoom);
      }
    } on TimeoutException {
      _setGpsStatus('GPS timed out. You can continue without coordinates.');
    } on LocationServiceDisabledException {
      _setGpsStatus(
        'Location services are off. Turn them on to use your current location.',
      );
      await _showLocationSettingsPrompt(
        title: 'Turn on location services',
        message: 'Enable device location services to place the scan pin at your current position.',
        actionLabel: 'Open location settings',
        openLocationSettings: true,
      );
    } on PermissionDeniedException {
      _setGpsStatus(
        'Location permission was denied. Grant access in app or browser settings to use GPS.',
      );
      await _showLocationSettingsPrompt(
        title: 'Location permission needed',
        message: 'Allow location access to fill in the scan coordinates automatically. You can still enter coordinates manually.',
        actionLabel: 'Open app settings',
      );
    } on UnsupportedError {
      _setGpsStatus('Location is unavailable on this device or browser.');
    } catch (error) {
      _setGpsStatus('Could not get GPS location: $error');
    } finally {
      if (mounted) {
        setState(() => _gpsLoading = false);
      }
    }
  }

  Future<void> _showLocationSettingsPrompt({
    required String title,
    required String message,
    required String actionLabel,
    bool openLocationSettings = false,
  }) async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: SoilDialogTitle(child: Text(title)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(
                _openLocationSettings(
                  openLocationSettings: openLocationSettings,
                ),
              );
            },
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _openLocationSettings({
    required bool openLocationSettings,
  }) async {
    try {
      final opened = openLocationSettings
          ? await Geolocator.openLocationSettings()
          : await Geolocator.openAppSettings();
      if (!opened) {
        _setGpsStatus(
          'Settings could not be opened here. Enable location in your device or browser settings.',
        );
      } else {
        _setGpsStatus('Settings opened. Return here and try location again.');
      }
    } catch (error) {
      _setGpsStatus('Could not open location settings: $error');
    }
  }

  void _setGpsStatus(String message) {
    if (mounted) {
      setState(() => _gpsStatus = message);
    }
  }

  void _applyBleReading(SoilSampleReading reading) {
    if (!mounted) {
      return;
    }
    _phController.text = '${reading.ph}';
    _ecController.text = '${reading.ec}';
    _moistureController.text = '${reading.moisture}';
    _temperatureController.text = '${reading.temperature}';
    if (reading.latitude != null && reading.longitude != null) {
      _latitudeController.text = reading.latitude!.toStringAsFixed(6);
      _longitudeController.text = reading.longitude!.toStringAsFixed(6);
    }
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
    setState(() {
      _latestBleReading = reading;
      _selectedLocation = location;
    });
    if (location != null && _mapReady) {
      _mapController.move(location, _mapController.camera.zoom);
    }
  }

  String get _bleStatusMessage {
    if (_bleError case final error?) {
      return error;
    }
    return switch (_bleConnectionState) {
      ProbeConnectionState.connected =>
        'BLE probe connected; readings update automatically.',
      ProbeConnectionState.scanning => 'Searching for a BLE soil probe…',
      ProbeConnectionState.disconnected => 'BLE probe disconnected.',
      ProbeConnectionState.unavailable => BleSoilProbeSource.unavailableMessage,
    };
  }

  String? _coordinateValidator(
    String? value, {
    required String label,
    required String otherValue,
    required double min,
    required double max,
  }) {
    final text = value?.trim() ?? '';
    if (text.isEmpty != otherValue.trim().isEmpty) {
      return 'Provide both latitude and longitude, or leave both blank.';
    }
    if (text.isEmpty) {
      return null;
    }
    final parsed = double.tryParse(text);
    if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
      return '$label must be between $min and $max.';
    }
    return null;
  }

  Future<void> _runScan({required bool submitForReview}) async {
    if (_isSubmitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final crop = _selectedCrop;
    if (submitForReview && !_hasValidCoordinates) {
      showSoilError(
        context,
        const ApiException(
          'Valid GPS coordinates are required before submitting for expert review.',
          statusCode: 422,
        ),
      );
      return;
    }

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
    final SoilSampleReading reading;
    if (_inputMode == _ScanInputMode.bleProbe) {
      final probeReading = _latestBleReading;
      if (probeReading == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No BLE probe readings are available. Choose Manual Input or connect a probe.',
            ),
          ),
        );
        return;
      }
      reading = SoilSampleReading(
        ph: probeReading.ph,
        ec: probeReading.ec,
        moisture: probeReading.moisture,
        temperature: probeReading.temperature,
        latitude: latitude,
        longitude: longitude,
        source: SoilSampleSource.bleProbe,
        capturedAt: probeReading.capturedAt,
      );
    } else {
      reading = _manualProbeSource.submitReading(
        ph: double.parse(_phController.text.trim()),
        ec: double.parse(_ecController.text.trim()),
        moisture: double.parse(_moistureController.text.trim()),
        temperature: double.parse(_temperatureController.text.trim()),
        latitude: latitude,
        longitude: longitude,
      );
    }

    setState(() => _isSubmitting = true);

    try {
      final data = await ApiService.instance.rateSoil(
        reading: reading,
        plantKey: crop?.name ?? _soilOnlyCropId,
        submitForReview: submitForReview,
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

      final String cropGradeDisplay = _selectedCropId == _soilOnlyCropId
          ? generalGradeDisplay
          : ratingPercent.isNotEmpty
          ? '$grade ($ratingPercent%)'
          : grade;

      final String textureDisplay = _photoCaptured
          ? (reading.moisture >= 50
                ? 'Moist fine-textured / loam-like (simulated)'
                : 'Drier coarse-textured / sandy-loam (simulated)')
          : 'Not captured';

      final scan = SoilScan(
        cropName: crop?.name ?? 'No Plant — Soil Analysis Only',
        scannedAt: reading.capturedAt,
        ph: reading.ph,
        ec: reading.ec,
        moisture: reading.moisture,
        temperature: reading.temperature,
        generalGrade: generalGradeDisplay,
        cropRelativeGrade: cropGradeDisplay,
        visualSoilClass: textureDisplay,
        remediationTip: tip,
        scanId: int.tryParse(data['scan_id']?.toString() ?? ''),
        cropId: _selectedCropId,
        cropRatings: cropRatingsFromJson(data['crop_ratings']),
        surveyInvitationAvailable: data['survey_invitation_available'] == true,
      );

      saveScan(scan);

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(
          builder: (context) => ReportScreen(
            scan: scan,
            transactionMessage: submitForReview
                ? 'Submitted for expert review'
                : 'Scan saved privately to My Logs',
          ),
        ),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      showSoilError(
        context,
        e,
        onRetry: () => _runScan(submitForReview: submitForReview),
      );
      if (e is ApiException && e.statusCode == 401) {
        await logOut(context);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedCropNote = _selectedCrop?.note;

    Widget metricField({
      required TextEditingController controller,
      required String label,
      required String validationLabel,
      required String example,
      required String explanation,
      required double min,
      required double max,
      bool signed = false,
    }) {
      return TextFormField(
        controller: controller,
        readOnly: _inputMode == _ScanInputMode.bleProbe,
        keyboardType: TextInputType.numberWithOptions(
          decimal: true,
          signed: signed,
        ),
        decoration: InputDecoration(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              const SizedBox(width: 4),
              Tooltip(
                message: explanation,
                triggerMode: TooltipTriggerMode.tap,
                child: const Icon(Icons.info_outline, size: 16),
              ),
            ],
          ),
          helperText: 'Example: $example',
        ),
        validator: (value) =>
            _numberInRange(value, label: validationLabel, min: min, max: max),
      );
    }

    Widget saveButton() => FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed:
          _isSubmitting ||
              (_inputMode == _ScanInputMode.bleProbe &&
                  _latestBleReading == null)
          ? null
          : () => _runScan(submitForReview: false),
      icon: _isSubmitting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.save_outlined),
      label: Text(_isSubmitting ? 'Saving…' : 'Save to My Logs (Private)'),
    );

    Widget submitButton() => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed:
          _isSubmitting ||
              !_hasValidCoordinates ||
              (_inputMode == _ScanInputMode.bleProbe &&
                  _latestBleReading == null)
          ? null
          : () => _runScan(submitForReview: true),
      icon: _isSubmitting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.fact_check_outlined),
      label: Text(
        _isSubmitting ? 'Submitting…' : 'Submit for Expert Evaluation',
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('New Soil Scan')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: MediaQuery.sizeOf(context).width < 600 ? 16 : 32,
                  vertical: 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Enter the soil readings, then choose whether to save them privately or submit them for expert review.',
                    ),
                    const SizedBox(height: 24),
                    SegmentedButton<_ScanInputMode>(
                      segments: const [
                        ButtonSegment<_ScanInputMode>(
                          value: _ScanInputMode.manual,
                          label: Text('Manual Input'),
                          icon: Icon(Icons.edit_outlined),
                        ),
                        ButtonSegment<_ScanInputMode>(
                          value: _ScanInputMode.bleProbe,
                          label: Text('BLE Probe Mode'),
                          icon: Icon(Icons.bluetooth_searching),
                        ),
                      ],
                      selected: {_inputMode},
                      onSelectionChanged: (selection) {
                        _selectInputMode(selection.first);
                      },
                    ),
                    if (_inputMode == _ScanInputMode.bleProbe) ...[
                      const SizedBox(height: 12),
                      Card(
                        child: ListTile(
                          leading: Icon(
                            _bleConnectionState ==
                                    ProbeConnectionState.connected
                                ? Icons.bluetooth_connected
                                : Icons.bluetooth_disabled_outlined,
                          ),
                          title: Text(
                            _bleConnectionState ==
                                    ProbeConnectionState.connected
                                ? 'BLE probe status: Connected'
                                : 'BLE probe status: Not paired',
                          ),
                          subtitle: Text(_bleStatusMessage),
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _gpsLoading
                              ? Icons.gps_not_fixed
                              : Icons.my_location_outlined,
                        ),
                        title: const Text('Automatic GPS'),
                        subtitle: Text(_gpsStatus),
                        trailing: IconButton(
                          tooltip: 'Retry GPS',
                          onPressed: _gpsLoading ? null : _fetchCurrentLocation,
                          icon: const Icon(Icons.refresh),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedCropId,
                      decoration: const InputDecoration(
                        labelText: 'Plant (optional)',
                        helperText:
                            'Choose soil-only analysis or a crop to compare.',
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: _soilOnlyCropId,
                          child: Text(
                            'No Plant — Soil Analysis Only',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (final group in _cropGroups) ...[
                          DropdownMenuItem<String>(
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
                            DropdownMenuItem<String>(
                              value: crop.id,
                              child: Text(
                                crop.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ],
                      onChanged: (value) {
                        if (value != null && !value.startsWith('__group_')) {
                          setState(() => _selectedCropId = value);
                        }
                      },
                    ),
                    if (_cropCatalogLoading)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(),
                      )
                    else if (_cropCatalogError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Crop list unavailable: $_cropCatalogError. '
                              'Soil-only analysis is still available.',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _cropCatalogLoading
                                  ? null
                                  : _loadCropCatalog,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry crop list'),
                            ),
                          ],
                        ),
                      )
                    else if (selectedCropNote != null &&
                        selectedCropNote.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(selectedCropNote),
                      ),
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.tips_and_updates_outlined,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSecondaryContainer,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Enter your measured soil values below. Have a BLE soil probe? Switch to BLE Probe Mode above for automatic readings.',
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final useTwoColumns = constraints.maxWidth >= 620;
                        final fieldWidth = useTwoColumns
                            ? (constraints.maxWidth - 16) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: fieldWidth,
                              child: metricField(
                                controller: _phController,
                                label: 'Soil pH',
                                validationLabel: 'Soil pH',
                                example: '5.5–7.5 pH',
                                explanation: 'Soil pH measures acidity or alkalinity, which affects nutrient availability to crops.',
                                min: 0,
                                max: 14,
                              ),
                            ),
                            SizedBox(
                              width: fieldWidth,
                              child: metricField(
                                controller: _ecController,
                                label: 'EC (dS/m)',
                                validationLabel: 'EC',
                                example: '0.1–2.0 dS/m',
                                explanation: 'Electrical conductivity estimates soluble salts, which can limit crop water uptake.',
                                min: 0,
                                max: 20,
                              ),
                            ),
                            SizedBox(
                              width: fieldWidth,
                              child: metricField(
                                controller: _moistureController,
                                label: 'Moisture (%)',
                                validationLabel: 'Moisture',
                                example: '20–60%',
                                explanation: 'Moisture measures water in the soil, which supports roots but varies with crop and conditions.',
                                min: 0,
                                max: 100,
                              ),
                            ),
                            SizedBox(
                              width: fieldWidth,
                              child: metricField(
                                controller: _temperatureController,
                                label: 'Temperature (°C)',
                                validationLabel: 'Temperature',
                                example: '15–30°C',
                                explanation: 'Soil temperature affects seed germination, root activity, and nutrient uptake.',
                                min: -10,
                                max: 60,
                                signed: true,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Pinpoint the scan location',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_inputMode == _ScanInputMode.manual) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _gpsLoading ? null : _fetchCurrentLocation,
                          icon: _gpsLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.my_location_outlined),
                          label: Text(
                            _gpsLoading
                                ? 'Getting location…'
                                : 'Use Current Location',
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _gpsStatus,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final useTwoColumns = constraints.maxWidth >= 620;
                        final fieldWidth = useTwoColumns
                            ? (constraints.maxWidth - 16) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: fieldWidth,
                              child: TextFormField(
                                controller: _latitudeController,
                                readOnly: _inputMode == _ScanInputMode.bleProbe,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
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
                                  otherValue: _longitudeController.text,
                                  min: -90,
                                  max: 90,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: fieldWidth,
                              child: TextFormField(
                                controller: _longitudeController,
                                readOnly: _inputMode == _ScanInputMode.bleProbe,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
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
                                  otherValue: _latitudeController.text,
                                  min: -180,
                                  max: 180,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final mapHeight = constraints.maxWidth >= 700
                            ? 360.0
                            : 280.0;
                        return SizedBox(
                          height: mapHeight,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(
                              children: [
                                FlutterMap(
                                  mapController: _mapController,
                                  options: MapOptions(
                                    initialCenter: _cabadbaranCenter,
                                    initialZoom: _initialMapZoom,
                                    minZoom: _minimumMapZoom,
                                    maxZoom: _maximumMapZoom,
                                    interactionOptions: InteractionOptions(
                                      flags:
                                          InteractiveFlag.pinchZoom |
                                          InteractiveFlag.pinchMove |
                                          InteractiveFlag.doubleTapZoom |
                                          (_mapPanEnabled
                                              ? InteractiveFlag.drag |
                                                    InteractiveFlag
                                                        .flingAnimation
                                              : 0),
                                    ),
                                    onMapReady: () {
                                      if (mounted) {
                                        setState(() => _mapReady = true);
                                        final location = _selectedLocation;
                                        if (location != null) {
                                          _animateMapTo(
                                            center: location,
                                            zoom: _mapController.camera.zoom,
                                          );
                                        }
                                      }
                                    },
                                    onPositionChanged: _onMapPositionChanged,
                                    onTap: _onMapTap,
                                  ),
                                  children: [
                                    TileLayer(
                                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                      userAgentPackageName:
                                          'com.example.soildex',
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
                                      expandedBuilder: (context) =>
                                          const Padding(
                                            padding: EdgeInsets.all(8),
                                            child: Text(
                                              '© OpenStreetMap contributors',
                                            ),
                                          ),
                                    ),
                                  ],
                                ),
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: FilledButton.tonalIcon(
                                    onPressed: () {
                                      setState(
                                        () => _mapPanEnabled = !_mapPanEnabled,
                                      );
                                    },
                                    icon: Icon(
                                      _mapPanEnabled
                                          ? Icons.lock_open
                                          : Icons.lock_outline,
                                    ),
                                    label: Text(
                                      _mapPanEnabled
                                          ? 'Lock Map Pan'
                                          : 'Unlock Map Pan',
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 8,
                                  bottom: 8,
                                  child: MapZoomControls(
                                    onZoomIn: () => _zoomMap(1),
                                    onZoomOut: () => _zoomMap(-1),
                                    onReset: _resetMapView,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tap the map to place the pin. Unlock map pan to drag the map beneath it and update coordinates. Pinch or use the controls to zoom.',
                    ),
                    const SizedBox(height: 16),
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
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 680) {
                          return Row(
                            children: [
                              Expanded(child: saveButton()),
                              const SizedBox(width: 12),
                              Expanded(child: submitButton()),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: saveButton(),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: submitButton(),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _hasValidCoordinates
                          ? 'Expert evaluation sends this scan to the review queue.'
                          : 'Expert evaluation requires valid latitude and longitude; private logs do not.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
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
  if (!parsed.isFinite) {
    return '$label must be a finite number.';
  }
  if (parsed < min || parsed > max) {
    return '$label must be between $min and $max.';
  }
  return null;
}
