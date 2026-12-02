import '../models/soil_sample_reading.dart';
import 'soil_probe_source.dart';

class BleSoilProbeSource implements SoilProbeSource {
  static const String unavailableMessage =
      'BLE probe not paired yet — using manual entry';

  @override
  String get sourceType => SoilSampleSource.bleProbe.value;

  @override
  Stream<ProbeConnectionState> get connectionState =>
      Stream<ProbeConnectionState>.value(ProbeConnectionState.unavailable);

  @override
  Stream<SoilSampleReading> get readings => const Stream<SoilSampleReading>.empty();

  @override
  Future<void> connect() async {
    throw UnsupportedError(unavailableMessage);
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<SoilSampleReading?> readOnce() async => null;

  SoilSampleReading parseBlePayload(List<int> bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('BLE probe payload cannot be empty.');
    }
    throw UnsupportedError(
      'BLE packet parsing is unavailable for ${bytes.length}-byte payloads '
      'until the probe packet format is defined.',
    );
  }
}
