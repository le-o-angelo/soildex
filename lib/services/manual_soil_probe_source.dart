import 'dart:async';

import '../models/soil_sample_reading.dart';
import 'soil_probe_source.dart';

class ManualSoilProbeSource implements SoilProbeSource {
  final StreamController<SoilSampleReading> _readingsController =
      StreamController<SoilSampleReading>.broadcast();
  final StreamController<ProbeConnectionState> _connectionStatesController =
      StreamController<ProbeConnectionState>.broadcast();

  ProbeConnectionState _connectionState = ProbeConnectionState.connected;
  SoilSampleReading? _latestReading;
  bool _disposed = false;

  @override
  String get sourceType => SoilSampleSource.manual.value;

  @override
  Stream<ProbeConnectionState> get connectionState =>
      Stream<ProbeConnectionState>.multi((controller) {
        controller.add(_connectionState);
        final subscription =
            _connectionStatesController.stream.listen(controller.add);
        controller.onCancel = subscription.cancel;
      });

  @override
  Stream<SoilSampleReading> get readings => _readingsController.stream;

  @override
  Future<void> connect() async {
    _setConnectionState(ProbeConnectionState.connected);
  }

  @override
  Future<void> disconnect() async {
    _setConnectionState(ProbeConnectionState.disconnected);
  }

  @override
  Future<SoilSampleReading?> readOnce() async => _latestReading;

  SoilSampleReading submitReading({
    required double ph,
    required double ec,
    required double moisture,
    required double temperature,
    double? latitude,
    double? longitude,
  }) {
    if (_disposed) {
      throw StateError('The manual soil probe source has been disposed.');
    }
    if (_connectionState != ProbeConnectionState.connected) {
      throw StateError('The manual soil probe source is disconnected.');
    }

    final reading = SoilSampleReading(
      ph: ph,
      ec: ec,
      moisture: moisture,
      temperature: temperature,
      latitude: latitude,
      longitude: longitude,
      source: SoilSampleSource.manual,
    );
    _latestReading = reading;
    _readingsController.add(reading);
    return reading;
  }

  Future<void> dispose() async {
    _disposed = true;
    await _readingsController.close();
    await _connectionStatesController.close();
  }

  void _setConnectionState(ProbeConnectionState state) {
    if (_connectionState == state) {
      return;
    }
    _connectionState = state;
    _connectionStatesController.add(state);
  }
}
