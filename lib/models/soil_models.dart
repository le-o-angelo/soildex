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
    _ => 'User',
  };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: _asInt(json['id']),
      username: (json['username'] ?? json['full_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'user').toString(),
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

  SoilScanRecord withOwnerDetailsFrom(SoilScanRecord source) {
    return SoilScanRecord(
      id: id,
      userId: userId,
      cropName: cropName,
      ph: ph,
      ec: ec,
      moisture: moisture,
      temperature: temperature,
      visualSoilClass: visualSoilClass,
      generalGrade: generalGrade,
      generalRatingPercent: generalRatingPercent,
      cropRelativeGrade: cropRelativeGrade,
      cropRelativePercent: cropRelativePercent,
      remediationTip: remediationTip,
      createdAt: createdAt,
      ownerName: ownerName ?? source.ownerName,
      ownerEmail: ownerEmail ?? source.ownerEmail,
      status: status,
      latitude: latitude,
      longitude: longitude,
      reviewNotes: reviewNotes,
      reviewedAt: reviewedAt,
    );
  }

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
        json['crop_relative_percent'] ??
        result['rating_percent'] ??
        generalRating;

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
      remediationTip:
          (json['remediation_tip'] ?? result['remediation_tip'] ?? '')
              .toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      ownerName:
          (json['owner_name'] ?? json['submitter_username'] ?? json['username'])
              ?.toString(),
      ownerEmail:
          (json['owner_email'] ?? json['submitter_email'] ?? json['email'])
              ?.toString(),
      status: (json['submission_status'] ?? json['status'])?.toString(),
      latitude: _asNullableDouble(json['latitude']),
      longitude: _asNullableDouble(json['longitude']),
      reviewNotes: json['review_notes']?.toString(),
      reviewedAt: _asDate(json['reviewed_at']),
    );
  }
}

class AuditLogRecord {
  const AuditLogRecord({
    required this.id,
    required this.action,
    required this.targetType,
    required this.createdAt,
    this.actorId,
    this.actorEmail,
    this.actorRole,
    this.targetId,
    this.details,
  });

  final int id;
  final int? actorId;
  final String? actorEmail;
  final String? actorRole;
  final String action;
  final String targetType;
  final int? targetId;
  final String? details;
  final DateTime createdAt;

  factory AuditLogRecord.fromJson(Map<String, dynamic> json) {
    return AuditLogRecord(
      id: _asInt(json['id']),
      actorId: _asNullableInt(json['actor_id']),
      actorEmail: json['actor_email']?.toString(),
      actorRole: json['actor_role']?.toString(),
      action: (json['action'] ?? '').toString(),
      targetType: (json['target_type'] ?? '').toString(),
      targetId: _asNullableInt(json['target_id']),
      details: json['details']?.toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
    );
  }
}

class SoilNotification {
  const SoilNotification({
    required this.id,
    required this.eventType,
    required this.title,
    required this.message,
    required this.isRead,
    required this.createdAt,
    this.actionRoute,
    this.referenceId,
  });

  final int id;
  final String eventType;
  final String title;
  final String message;
  final bool isRead;
  final DateTime createdAt;
  final String? actionRoute;
  final int? referenceId;

  SoilNotification copyWith({bool? isRead}) {
    return SoilNotification(
      id: id,
      eventType: eventType,
      title: title,
      message: message,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt,
      actionRoute: actionRoute,
      referenceId: referenceId,
    );
  }

  factory SoilNotification.fromJson(Map<String, dynamic> json) {
    return SoilNotification(
      id: _asInt(json['id']),
      eventType: (json['event_type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      isRead: json['is_read'] == true,
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      actionRoute: json['action_route']?.toString(),
      referenceId: _asNullableInt(json['reference_id']),
    );
  }
}

class NotificationFeed {
  const NotificationFeed({
    required this.notifications,
    required this.unreadCount,
  });

  final List<SoilNotification> notifications;
  final int unreadCount;

  factory NotificationFeed.fromJson(Map<String, dynamic> json) {
    final notifications = (json['notifications'] as List<dynamic>? ?? [])
        .map((item) => SoilNotification.fromJson(item as Map<String, dynamic>))
        .toList();
    return NotificationFeed(
      notifications: notifications,
      unreadCount: _asInt(json['unread_count']),
    );
  }
}

class IssueReport {
  const IssueReport({
    required this.id,
    required this.reporterId,
    required this.category,
    required this.description,
    required this.status,
    required this.createdAt,
    this.reporterName,
    this.reporterEmail,
    this.scanId,
    this.resolutionNotes,
    this.resolvedAt,
    this.resolvedByUsername,
  });

  final int id;
  final int reporterId;
  final String category;
  final String description;
  final String status;
  final DateTime createdAt;
  final String? reporterName;
  final String? reporterEmail;
  final int? scanId;
  final String? resolutionNotes;
  final DateTime? resolvedAt;
  final String? resolvedByUsername;

  factory IssueReport.fromJson(Map<String, dynamic> json) {
    final reporter = json['reporter'] is Map<String, dynamic>
        ? json['reporter'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return IssueReport(
      id: _asInt(json['id']),
      reporterId: _asInt(json['reporter_id']),
      category: (json['category'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      createdAt: _asDate(json['created_at']) ?? DateTime.now(),
      reporterName: reporter['username']?.toString(),
      reporterEmail: reporter['email']?.toString(),
      scanId: _asNullableInt(json['scan_id']),
      resolutionNotes: json['resolution_notes']?.toString(),
      resolvedAt: _asDate(json['resolved_at']),
      resolvedByUsername: json['resolved_by_username']?.toString(),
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
    this.createdAt,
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
  final DateTime? createdAt;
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
      createdAt: _asDate(json['created_at']),
      reviewedAt: _asDate(json['reviewed_at']),
      reviewNotes: json['review_notes']?.toString(),
    );
  }
}

class HeatmapData {
  const HeatmapData({required this.scans, this.updatedAsOf});

  final List<HeatmapScan> scans;
  final DateTime? updatedAsOf;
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

int? _asNullableInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return value == null ? null : int.tryParse(value.toString());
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

String formatScanDateTime(DateTime date) {
  final local = date.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${formatScanDate(local)} · $hour:$minute';
}

String formatPercent(double value) {
  return value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
}
