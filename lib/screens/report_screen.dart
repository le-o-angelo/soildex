import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/mock_data.dart';
import '../models/soil_models.dart' show CropRating;
import 'dashboard_screen.dart';
import '../widgets/crop_rankings_button.dart';

/// Shows one finished scan: numbers, grades, texture, and advice.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.scan, this.transactionMessage});

  /// The reading this page was opened with.
  final SoilScan scan;
  final String? transactionMessage;

  void _backToDashboard(BuildContext context) {
    // A fresh dashboard reads the in-memory list, including any new scan.
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute<void>(builder: (context) => const DashboardScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Report'),
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                scan.cropName,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(formatScanDate(scan.scannedAt)),
              if (transactionMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.green.shade300),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: Colors.green.shade800),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          transactionMessage!,
                          style: TextStyle(
                            color: Colors.green.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _MetricRow(label: 'Soil pH', value: '${scan.ph}'),
                      _MetricRow(label: 'EC', value: '${scan.ec} dS/m'),
                      _MetricRow(label: 'Moisture', value: '${scan.moisture}%'),
                      _MetricRow(
                        label: 'Temperature',
                        value: '${scan.temperature} °C',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (scan.cropId == 'soil_only')
                _GradeCard(
                  label: 'General Soil Rating',
                  value: scan.generalGrade,
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: _GradeCard(
                        label: 'General Grade',
                        value: scan.generalGrade,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _GradeCard(
                        label: 'Crop-Relative Grade',
                        value: scan.cropRelativeGrade,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  title: const Text('Visual soil texture'),
                  subtitle: Text(scan.visualSoilClass),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('Remediation advice'),
                  subtitle: Text(scan.remediationTip),
                ),
              ),
              if (scan.scanId != null) ...[
                const SizedBox(height: 8),
                _LogLocationSection(scan: scan),
              ],
              if (scan.cropRatings.isNotEmpty) ...[
                const SizedBox(height: 8),
                _CropRatingSelector(
                  ratings: scan.cropRatings,
                  initialCropId: scan.cropId,
                ),
              ],
              if (scan.scanId case final scanId?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: CropRankingsButton(
                    scanId: scanId,
                    cropRatings: scan.cropRatings,
                  ),
                ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () => _backToDashboard(context),
                child: const Text('Back to Dashboard'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogLocationSection extends StatefulWidget {
  const _LogLocationSection({required this.scan});

  final SoilScan scan;

  @override
  State<_LogLocationSection> createState() => _LogLocationSectionState();
}

class _LogLocationSectionState extends State<_LogLocationSection> {
  static const double _initialZoom = 15;
  static const double _minimumZoom = 3;
  static const double _maximumZoom = 20;

  final MapController _mapController = MapController();
  bool _mapReady = false;

  bool get _hasValidCoordinates {
    final latitude = widget.scan.latitude;
    final longitude = widget.scan.longitude;
    return latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180;
  }

  String get _approvalStatus => switch (widget.scan.status) {
    'approved' => 'Approved',
    'pending_review' => 'Pending review',
    'rejected' => 'Rejected',
    _ => 'Pending / unapproved',
  };

  Color get _statusColor => widget.scan.status == 'approved'
      ? Colors.green.shade800
      : widget.scan.status == 'rejected'
      ? Colors.red.shade800
      : Colors.orange.shade900;

  void _zoomBy(double amount) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    final zoom = (camera.zoom + amount)
        .clamp(_minimumZoom, _maximumZoom)
        .toDouble();
    _mapController.move(camera.center, zoom);
  }

  void _resetMap() {
    if (!_mapReady) return;
    _mapController.move(
      LatLng(widget.scan.latitude!, widget.scan.longitude!),
      _initialZoom,
    );
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final latitude = widget.scan.latitude;
    final longitude = widget.scan.longitude;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Log location', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    widget.scan.status == 'approved'
                        ? Icons.verified_outlined
                        : Icons.pending_outlined,
                    color: _statusColor,
                    size: 18,
                  ),
                  label: Text(_approvalStatus),
                  labelStyle: TextStyle(
                    color: _statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text('Scan #${widget.scan.scanId} · ${widget.scan.cropName}'),
                Text(
                  'pH ${widget.scan.ph} · ${widget.scan.generalGrade} grade',
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!_hasValidCoordinates)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.location_off_outlined),
                title: Text('Location unavailable'),
                subtitle: Text(
                  'This log does not have valid latitude and longitude coordinates.',
                ),
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 280,
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: LatLng(latitude!, longitude!),
                          initialZoom: _initialZoom,
                          minZoom: _minimumZoom,
                          maxZoom: _maximumZoom,
                          interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.none,
                          ),
                          onMapReady: () {
                            if (mounted) setState(() => _mapReady = true);
                          },
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.example.soildex',
                          ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: LatLng(latitude, longitude),
                                width: 44,
                                height: 52,
                                child: Icon(
                                  Icons.location_on,
                                  color: _statusColor,
                                  size: 44,
                                ),
                              ),
                            ],
                          ),
                          SimpleAttributionLayer.singleLink(
                            text: '© OpenStreetMap contributors',
                          ),
                        ],
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Column(
                          children: [
                            _MapControlButton(
                              tooltip: 'Zoom in',
                              icon: Icons.add,
                              onPressed: () => _zoomBy(1),
                            ),
                            const SizedBox(height: 4),
                            _MapControlButton(
                              tooltip: 'Zoom out',
                              icon: Icons.remove,
                              onPressed: () => _zoomBy(-1),
                            ),
                            const SizedBox(height: 4),
                            _MapControlButton(
                              tooltip: 'Reset map',
                              icon: Icons.my_location,
                              onPressed: _resetMap,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(8),
      elevation: 2,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon),
      ),
    );
  }
}

class _CropRatingSelector extends StatefulWidget {
  const _CropRatingSelector({
    required this.ratings,
    required this.initialCropId,
  });

  final Map<String, CropRating> ratings;
  final String? initialCropId;

  @override
  State<_CropRatingSelector> createState() => _CropRatingSelectorState();
}

class _CropRatingSelectorState extends State<_CropRatingSelector> {
  late String _selectedCropId;

  @override
  void initState() {
    super.initState();
    _selectedCropId = widget.ratings.containsKey(widget.initialCropId)
        ? widget.initialCropId!
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final selectedRating = widget.ratings[_selectedCropId];
    const categories = {
      'cereal': 'Cereals',
      'legume': 'Legumes',
      'vegetable': 'Vegetables',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Compare a crop for this soil',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedCropId,
              decoration: const InputDecoration(
                labelText: 'Crop suitability',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Overall soil rating'),
                ),
                for (final entry in categories.entries) ...[
                  DropdownMenuItem(
                    value: '__group_${entry.key}',
                    enabled: false,
                    child: Text(
                      entry.value,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  for (final rating in widget.ratings.values.where(
                    (item) => item.plantCategory == entry.key,
                  ))
                    DropdownMenuItem(
                      value: rating.cropId,
                      child: Text(
                        rating.name,
                        maxLines: 1,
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
            if (selectedRating != null) ...[
              const SizedBox(height: 12),
              Text(
                '${selectedRating.score.toStringAsFixed(1)}% · '
                'Grade ${selectedRating.grade}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(selectedRating.summary),
            ],
          ],
        ),
      ),
    );
  }
}

/// One label on the left and its reading on the right.
class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: Theme.of(context).textTheme.titleMedium),
        ],
      ),
    );
  }
}

/// A card used for General Grade and Crop-Relative Grade.
class _GradeCard extends StatelessWidget {
  const _GradeCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
      ),
    );
  }
}
