import '../models/soil_sample_reading.dart';

enum ProbeConnectionState {
  disconnected,
  scanning,
  connected,
  unavailable,
}

abstract interface class SoilProbeSource {
  String get sourceType;

  Stream<ProbeConnectionState> get connectionState;

  Stream<SoilSampleReading> get readings;

  Future<void> connect();

  Future<void> disconnect();

  Future<SoilSampleReading?> readOnce();
}
