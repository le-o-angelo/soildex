enum SoilSampleSource {
  manual('manual'),
  bleProbe('ble_probe');

  const SoilSampleSource(this.value);

  final String value;
}

class SoilSampleReading {
  SoilSampleReading({
    required this.ph,
    required this.ec,
    required this.moisture,
    required this.temperature,
    this.latitude,
    this.longitude,
    this.source = SoilSampleSource.manual,
    DateTime? capturedAt,
  }) : capturedAt = capturedAt ?? DateTime.now() {
    _validateRange(ph, 'ph', 0, 14);
    _validateRange(ec, 'ec', 0, 20);
    _validateRange(moisture, 'moisture', 0, 100);
    _validateRange(temperature, 'temperature', -10, 60);
    final latitudeValue = latitude;
    if (latitudeValue != null) {
      _validateRange(latitudeValue, 'latitude', -90, 90);
    }
    final longitudeValue = longitude;
    if (longitudeValue != null) {
      _validateRange(longitudeValue, 'longitude', -180, 180);
    }
    if ((latitudeValue == null) != (longitudeValue == null)) {
      throw ArgumentError('Latitude and longitude must be provided together.');
    }
  }

  final double ph;
  final double ec;
  final double moisture;
  final double temperature;
  final double? latitude;
  final double? longitude;
  final SoilSampleSource source;
  final DateTime capturedAt;

  Map<String, dynamic> toApiPayload({bool submitForReview = false}) {
    if (submitForReview && (latitude == null || longitude == null)) {
      throw ArgumentError(
        'Latitude and longitude are required to submit a reading for review.',
      );
    }

    return {
      'ph': ph,
      'ec': ec,
      'moisture': moisture,
      'temperature': temperature,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      'submit_for_review': submitForReview,
    };
  }
}

void _validateRange(double value, String field, double min, double max) {
  if (!value.isFinite || value < min || value > max) {
    throw ArgumentError.value(
      value,
      field,
      'must be a finite number between $min and $max.',
    );
  }
}
