// Records returned by the SoilDex API.

class CropOption {
  const CropOption({
    required this.id,
    required this.name,
    required this.plantCategory,
    this.note = '',
  });

  final String id;
  final String name;
  final String plantCategory;
  final String note;

  factory CropOption.fromJson(Map<String, dynamic> json) {
    return CropOption(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      plantCategory: (json['plant_category'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
    );
  }
}

class CropGroup {
  const CropGroup({required this.plantCategory, required this.crops});

  final String plantCategory;
  final List<CropOption> crops;

  String get label => switch (plantCategory) {
    'cereal' => 'Cereals',
    'legume' => 'Legumes',
    'vegetable' => 'Vegetables',
    _ => plantCategory,
  };

  factory CropGroup.fromJson(Map<String, dynamic> json) {
    final crops = json['crops'] as List<dynamic>? ?? const [];
    return CropGroup(
      plantCategory: (json['plant_category'] ?? '').toString(),
      crops: crops
          .map((item) => CropOption.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class CropCatalog {
  const CropCatalog({required this.groups});

  final List<CropGroup> groups;

  List<CropOption> get crops => [for (final group in groups) ...group.crops];

  factory CropCatalog.fromJson(Map<String, dynamic> json) {
    final groups = json['groups'] as List<dynamic>? ?? const [];
    return CropCatalog(
      groups: groups
          .map((item) => CropGroup.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class CropRanking {
  const CropRanking({
    required this.rank,
    required this.cropId,
    required this.name,
    required this.plantCategory,
    required this.suitabilityScore,
    required this.grade,
    required this.reason,
  });

  final int rank;
  final String cropId;
  final String name;
  final String plantCategory;
  final double suitabilityScore;
  final String grade;
  final String reason;

  String get categoryLabel => switch (plantCategory) {
    'cereal' => 'Cereal',
    'legume' => 'Legume',
    'vegetable' => 'Vegetable',
    _ => plantCategory,
  };

  factory CropRanking.fromJson(Map<String, dynamic> json) {
    return CropRanking(
      rank: _asInt(json['rank']),
      cropId: (json['crop_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      plantCategory: (json['plant_category'] ?? '').toString(),
      suitabilityScore: _asDouble(json['suitability_score'] ?? json['score']),
      grade: (json['grade'] ?? '').toString(),
      reason: (json['reason'] ?? json['summary'] ?? '').toString(),
    );
  }
}

class CropRating {
  const CropRating({
    required this.cropId,
    required this.name,
    required this.score,
    required this.grade,
    required this.plantCategory,
    required this.summary,
  });

  final String cropId;
  final String name;
  final double score;
  final String grade;
  final String plantCategory;
  final String summary;

  factory CropRating.fromJson(String cropId, Map<String, dynamic> json) {
    return CropRating(
      cropId: cropId,
      name: (json['name'] ?? cropId).toString(),
      score: _asDouble(json['score'] ?? json['suitability_score']),
      grade: (json['grade'] ?? '').toString(),
      plantCategory: (json['plant_category'] ?? '').toString(),
      summary: (json['summary'] ?? json['reason'] ?? '').toString(),
    );
  }

  CropRanking toRanking(int rank) {
    return CropRanking(
      rank: rank,
      cropId: cropId,
      name: name,
      plantCategory: plantCategory,
      suitabilityScore: score,
      grade: grade,
      reason: summary,
    );
  }
}

Map<String, CropRating> cropRatingsFromJson(Object? json) {
  if (json is! Map) {
    return const {};
  }
  return {
    for (final entry in json.entries)
      if (entry.key is String && entry.value is Map<String, dynamic>)
        entry.key as String: CropRating.fromJson(
          entry.key as String,
          entry.value as Map<String, dynamic>,
        ),
  };
}

List<CropRanking> rankCropRatings(Map<String, CropRating> ratings) {
  final sorted = ratings.values.toList()
    ..sort((left, right) {
      final scoreOrder = right.score.compareTo(left.score);
      return scoreOrder != 0 ? scoreOrder : left.name.compareTo(right.name);
    });
  return [
    for (var index = 0; index < sorted.length; index++)
      sorted[index].toRanking(index + 1),
  ];
}

class CropSuitability {
  const CropSuitability({
    required this.cropId,
    required this.suitabilityScore,
    required this.grade,
    required this.reason,
  });

  final String cropId;
  final double suitabilityScore;
  final String grade;
  final String reason;

  factory CropSuitability.fromJson(Map<String, dynamic> json) {
    return CropSuitability(
      cropId: (json['crop_id'] ?? '').toString(),
      suitabilityScore: _asDouble(json['suitability_score']),
      grade: (json['grade'] ?? '').toString(),
      reason: (json['reason'] ?? '').toString(),
    );
  }
}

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

class PageResult<T> {
  const PageResult({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.totalPages,
    required this.hasNext,
    required this.hasPrev,
  });

  final List<T> items;
  final int total;
  final int page;
  final int pageSize;
  final int totalPages;
  final bool hasNext;
  final bool hasPrev;

  factory PageResult.empty({int page = 1, int pageSize = 12}) {
    return PageResult<T>(
      items: <T>[],
      total: 0,
      page: page,
      pageSize: pageSize,
      totalPages: 0,
      hasNext: false,
      hasPrev: false,
    );
  }

  factory PageResult.fromJson(
    Object? json, {
    required int requestedPage,
    required int requestedPageSize,
    required T Function(Map<String, dynamic>) parseItem,
  }) {
    Map<String, dynamic> parseObject(Object? value) {
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return Map<String, dynamic>.from(value);
      throw const FormatException('Unexpected paginated item from the server.');
    }

    if (json is List) {
      final allItems = json
          .map((item) => parseItem(parseObject(item)))
          .toList();
      final totalPages = (allItems.length / requestedPageSize).ceil();
      final start = (requestedPage - 1) * requestedPageSize;
      final requestedEnd = start + requestedPageSize;
      final end = requestedEnd < allItems.length
          ? requestedEnd
          : allItems.length;
      final items = start >= allItems.length
          ? <T>[]
          : allItems.sublist(start, end);
      return PageResult<T>(
        items: items,
        total: allItems.length,
        page: requestedPage,
        pageSize: requestedPageSize,
        totalPages: totalPages,
        hasNext: requestedPage < totalPages,
        hasPrev: requestedPage > 1 && allItems.isNotEmpty,
      );
    }
    if (json is! Map) {
      throw const FormatException(
        'Unexpected paginated response from the server.',
      );
    }
    final response = Map<String, dynamic>.from(json);
    final rawItems = response['items'];
    if (rawItems is! List) {
      throw const FormatException('Paginated response is missing its items.');
    }
    final total = _asInt(response['total']);
    final page = _asInt(response['page'], fallback: requestedPage);
    final pageSize = _asInt(response['page_size'], fallback: requestedPageSize);
    final totalPages = _asInt(
      response['total_pages'],
      fallback: (total / pageSize).ceil(),
    );
    return PageResult<T>(
      items: rawItems.map((item) => parseItem(parseObject(item))).toList(),
      total: total,
      page: page,
      pageSize: pageSize,
      totalPages: totalPages,
      hasNext: response['has_next'] == true || page < totalPages,
      hasPrev: response['has_prev'] == true || (page > 1 && total > 0),
    );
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
    this.cropType,
    this.plantCategory,
    this.cropRatings = const {},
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
  final String? cropType;
  final String? plantCategory;
  final Map<String, CropRating> cropRatings;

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
      cropType: cropType,
      plantCategory: plantCategory,
      cropRatings: cropRatings,
    );
  }

  factory SoilScanRecord.fromJson(Map<String, dynamic> json) {
    final result = json['result'] is Map<String, dynamic>
        ? json['result'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final generalGrade =
        json['overall_grade'] ??
        json['general_grade'] ??
        result['overall_grade'] ??
        result['general_grade'] ??
        result['grade'];
    final generalRating =
        json['overall_score'] ??
        json['general_rating_percent'] ??
        result['overall_score'] ??
        result['general_rating_percent'] ??
        result['rating_percent'];
    final cropGrade =
        json['crop_relative_grade'] ?? result['grade'] ?? generalGrade;
    final cropRating =
        json['crop_relative_percent'] ??
        result['rating_percent'] ??
        generalRating;
    final cropType = json['crop_type']?.toString();
    final plant = json['plant'] ?? result['plant'];
    final cropName =
        json['crop_name'] ??
        (cropType == 'soil_only'
            ? 'No Plant — Soil Analysis Only'
            : plant ?? cropType ?? '');

    return SoilScanRecord(
      id: _asInt(json['id']),
      userId: _asInt(json['user_id']),
      cropName: cropName.toString(),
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
      cropType: cropType,
      plantCategory: json['plant_category']?.toString(),
      cropRatings: cropRatingsFromJson(json['crop_ratings']),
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
    this.overallGrade,
    this.overallScore,
    this.cropType,
    this.plantCategory,
    this.cropSuitability,
    this.cropRatings = const {},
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
  final String? overallGrade;
  final double? overallScore;
  final String? cropType;
  final String? plantCategory;
  final CropSuitability? cropSuitability;
  final Map<String, CropRating> cropRatings;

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
      overallGrade: json['overall_grade']?.toString(),
      overallScore: _asNullableDouble(json['overall_score']),
      cropType: json['crop_type']?.toString(),
      plantCategory: json['plant_category']?.toString(),
      cropSuitability: json['crop_suitability'] is Map<String, dynamic>
          ? CropSuitability.fromJson(
              json['crop_suitability'] as Map<String, dynamic>,
            )
          : null,
      cropRatings: cropRatingsFromJson(json['crop_ratings']),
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

int _asInt(Object? value, {int fallback = 0}) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse(value?.toString() ?? '') ?? fallback;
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
