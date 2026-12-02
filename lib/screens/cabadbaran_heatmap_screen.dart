import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/soil_models.dart';
import '../services/api_service.dart';
import '../widgets/soil_widgets.dart';
import '../theme/soil_theme.dart';

class CabadbaranHeatmapScreen extends StatefulWidget {
  const CabadbaranHeatmapScreen({super.key});

  @override
  State<CabadbaranHeatmapScreen> createState() =>
      _CabadbaranHeatmapScreenState();
}

class _CabadbaranHeatmapScreenState extends State<CabadbaranHeatmapScreen> {
  static const LatLng _cabadbaranCenter = LatLng(9.1228, 125.5347);

  List<HeatmapScan> _scans = const [];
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
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Approved soil scans within 25 km',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh heatmap',
                  onPressed: _loadHeatmap,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
          ),
          Expanded(
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: _cabadbaranCenter,
                initialZoom: 12,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.soildex',
                ),
                MarkerLayer(
                  markers: [
                    for (final scan in _scans)
                      Marker(
                        point: LatLng(scan.latitude, scan.longitude),
                        width: 40,
                        height: 48,
                        child: Tooltip(
                          message:
                              '${scan.grade} · pH ${scan.ph} · EC ${scan.ec}',
                          child: const Icon(
                            Icons.location_on,
                            size: 40,
                            color: soilForest,
                          ),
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
          if (_loading)
            const LinearProgressIndicator()
          else if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              actions: [
                TextButton(
                  onPressed: _loadHeatmap,
                  child: const Text('Retry'),
                ),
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
}
