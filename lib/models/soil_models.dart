// Records returned by the SoilDex API.

class CropChoice {
  const CropChoice(this.label, this.plantKey);

  /// Name shown in the app and saved on the scan.
  final String label;

  /// Key the soil model already understands (see CROP_TO_CATEGORY).
  final String plantKey;
}

/// Local crops whose names match the backend crop map.
const List<CropChoice> targetCrops = <CropChoice>[
  CropChoice('Paddy Rice', 'palay'),
  CropChoice('Mais', 'mais'),
  CropChoice('Cacao', 'cacao'),
  CropChoice('Munggo', 'munggo'),
  CropChoice('Kamatis', 'kamatis'),
  CropChoice('Talong', 'talong'),
  CropChoice('Kamote', 'kamote'),
];

class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.email,
    required this.role,
    this.createdAt,
  });

  final int id;
  final String username;
  final String email;
  final String role;
  final DateTime? createdAt;

  String get fullName => username;

  bool get isAdmin => role == 'admin';

  String get roleLabel => switch (role) {
    'admin' => 'Admin',
    'expert' => 'Expert',
    _ => 'Farmer',
  };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: _asInt(json['id']),
      username: (json['username'] ?? json['full_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'farmer').toString(),
      createdAt: _asDate(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'email': email,
      'role': role,
      'created_at': createdAt?.toIso8601String(),
    };
  }
}

class SoilScanRecord {
  const SoilScanRecord({
    required this.id,
    required this.userId,
    required this.cropName,
    required this.ph,
    required this.ec,
    required this.moisture,
    required this.temperature,
    required this.visualSoilClass,
    required this.generalGrade,
    required this.generalRatingPercent,
    required this.cropRelativeGrade,
    required this.cropRelativePercent,
    required this.remediationTip,
    required this.createdAt,
    this.ownerName,
    this.ownerEmail,
    this.status,
    this.latitude,
    this.longitude,
    this.reviewNotes,
    this.reviewedAt,
  });

  final int id;
  final int userId;
  final String cropName;
  final double ph;
  final double ec;
  final double moisture;
  final double temperature;
  final String visualSoilClass;
  final String generalGrade;
  final double generalRatingPercent;
  final String cropRelativeGrade;
  final double cropRelativePercent;
  final String remediationTip;
  final DateTime createdAt;
  final String? ownerName;
  final String? ownerEmail;
  final String? status;
  final double? latitude;
  final double? longitude;
  final String? reviewNotes;
  final DateTime? reviewedAt;

  bool get hasValidCoordinates {
    final latitudeValue = latitude;
    final longitudeValue = longitude;
    return latitudeValue != null &&
        longitudeValue != null &&
        latitudeValue.isFinite &&
        longitudeValue.isFinite &&
        latitudeValue >= -90 &&
        latitudeValue <= 90 &&
        longitudeValue >= -180 &&
        longitudeValue <= 180;
  }

  bool get canSubmitForReview =>
      status == 'personal_only' && hasValidCoordinates;

  factory SoilScanRecord.fromJson(Map<String, dynamic> json) {
    final result = json['result'] is Map<String, dynamic>
        ? json['result'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final generalGrade =
        json['general_grade'] ?? result['general_grade'] ?? result['grade'];
    final generalRating =
        json['general_rating_percent'] ??
        result['general_rating_percent'] ??
        result['rating_percent'];
    final cropGrade =
        json['crop_relative_grade'] ?? result['grade'] ?? generalGrade;
    final cropRating =
        json['crop_relative_percent'] ?? result['rating_percent'] ?? generalRating;

    return SoilScanRecord(
      id: _asInt(json['id']),
      userId: _asInt(json['user_id']),
      cropName: (json['crop_name'] ?? json['plant'] ?? result['plant'] ?? '')
          .toString(),
      ph: _asDouble(json['ph']),
      ec: _asDouble(json['ec']),
      moisture: _asDouble(json['moisture']),
      temperature: _asDouble(json['temperature']),
      visualSoilClass: (json['visual_soil_class'] ?? 'Not captured').toString(),
      generalGrade: (generalGrade ?? '').toString(),
      generalRatingPercent: _asDouble(generalRating),
      cropRelativeGrade: (cropGrade ?? '').toString(),
      cropRelativePercent: _asDouble(cropRating),
      remediationTip: (json['remediation_tip'] ?? result['remediation_tip'] ?? '')
          .toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      ownerName: (json['owner_name'] ?? json['username'])?.toString(),
      ownerEmail: (json['owner_email'] ?? json['email'])?.toString(),
      status: (json['submission_status'] ?? json['status'])?.toString(),
      latitude: _asNullableDouble(json['latitude']),
      longitude: _asNullableDouble(json['longitude']),
      reviewNotes: json['review_notes']?.toString(),
      reviewedAt: _asDate(json['reviewed_at']),
    );
  }
}

class HeatmapScan {
  const HeatmapScan({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.grade,
    required this.ph,
    required this.ec,
    required this.moisture,
    required this.temperature,
    this.score,
    this.reviewedAt,
    this.reviewNotes,
  });

  final int id;
  final double latitude;
  final double longitude;
  final String grade;
  final double? score;
  final double ph;
  final double ec;
  final double moisture;
  final double temperature;
  final DateTime? reviewedAt;
  final String? reviewNotes;

  factory HeatmapScan.fromJson(Map<String, dynamic> json) {
    return HeatmapScan(
      id: _asInt(json['id']),
      latitude: _asDouble(json['latitude']),
      longitude: _asDouble(json['longitude']),
      grade: (json['grade'] ?? '').toString(),
      score: _asNullableDouble(json['score'] ?? json['rating']),
      ph: _asDouble(json['ph']),
      ec: _asDouble(json['ec']),
      moisture: _asDouble(json['moisture']),
      temperature: _asDouble(json['temperature']),
      reviewedAt: _asDate(json['reviewed_at']),
      reviewNotes: json['review_notes']?.toString(),
    );
  }
}

class CropCount {
  const CropCount({required this.cropName, required this.count});

  final String cropName;
  final int count;

  factory CropCount.fromJson(Map<String, dynamic> json) {
    return CropCount(
      cropName: (json['crop_name'] ?? '').toString(),
      count: _asInt(json['count']),
    );
  }
}

class AdminOverview {
  const AdminOverview({
    required this.totalUsers,
    required this.totalFarmers,
    required this.totalScans,
    required this.averageCropRating,
    required this.mostScannedCrops,
    required this.users,
    required this.recentScans,
  });

  final int totalUsers;
  final int totalFarmers;
  final int totalScans;
  final double averageCropRating;
  final List<CropCount> mostScannedCrops;
  final List<UserProfile> users;
  final List<SoilScanRecord> recentScans;

  String get topCrop =>
      mostScannedCrops.isEmpty ? '—' : mostScannedCrops.first.cropName;

  factory AdminOverview.fromJson(Map<String, dynamic> json) {
    final crops = (json['most_scanned_crops'] as List<dynamic>? ?? [])
        .map((item) => CropCount.fromJson(item as Map<String, dynamic>))
        .toList();
    final users = (json['users'] as List<dynamic>? ?? [])
        .map((item) => UserProfile.fromJson(item as Map<String, dynamic>))
        .toList();
    final scans = (json['recent_scans'] as List<dynamic>? ?? [])
        .map((item) => SoilScanRecord.fromJson(item as Map<String, dynamic>))
        .toList();
    return AdminOverview(
      totalUsers: _asInt(json['total_users']),
      totalFarmers: _asInt(json['total_farmers']),
      totalScans: _asInt(json['total_scans']),
      averageCropRating: _asDouble(json['average_crop_rating']),
      mostScannedCrops: crops,
      users: users,
      recentScans: scans,
    );
  }
}

int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _asDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

double? _asNullableDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  return value == null ? null : double.tryParse(value.toString());
}

DateTime? _asDate(Object? value) {
  if (value == null) {
    return null;
  }
  return DateTime.tryParse(value.toString());
}

String formatScanDate(DateTime date) {
  const months = <String>[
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
  final local = date.toLocal();
  return '${local.day} ${months[local.month - 1]} ${local.year}';
}

String formatPercent(double value) {
  return value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
}
