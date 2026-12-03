class SurveyStatus {
  const SurveyStatus({
    required this.eligible,
    required this.surveyActive,
    required this.available,
    this.invitationStatus,
    this.scanId,
  });

  final bool eligible;
  final bool surveyActive;
  final bool available;
  final String? invitationStatus;
  final int? scanId;

  factory SurveyStatus.fromJson(Map<String, dynamic> json) {
    return SurveyStatus(
      eligible: json['eligible'] == true,
      surveyActive: json['survey_active'] == true,
      available: json['available'] == true,
      invitationStatus: json['invitation_status']?.toString(),
      scanId: _surveyIntOrNull(json['scan_id']),
    );
  }
}

class SurveyQuestionAnalytics {
  const SurveyQuestionAnalytics({
    required this.key,
    required this.label,
    required this.averageScore,
    required this.distribution,
  });

  final String key;
  final String label;
  final double? averageScore;
  final Map<int, int> distribution;

  factory SurveyQuestionAnalytics.fromJson(Map<String, dynamic> json) {
    final rawDistribution = json['distribution'];
    final distribution = <int, int>{
      for (var score = 1; score <= 5; score++)
        score: rawDistribution is Map
            ? _surveyInt(rawDistribution['$score'])
            : 0,
    };
    return SurveyQuestionAnalytics(
      key: (json['key'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      averageScore: _surveyDoubleOrNull(json['average_score']),
      distribution: distribution,
    );
  }
}

class SurveyResponseSummary {
  const SurveyResponseSummary({
    required this.id,
    required this.username,
    this.scanId,
    required this.submittedAt,
    required this.ratings,
    this.comment,
  });

  final int id;
  final String username;
  final int? scanId;
  final DateTime? submittedAt;
  final Map<String, int> ratings;
  final String? comment;

  factory SurveyResponseSummary.fromJson(Map<String, dynamic> json) {
    final rawRatings = json['ratings'];
    final ratings = <String, int>{
      if (rawRatings is Map)
        for (final entry in rawRatings.entries)
          if (entry.key is String) entry.key as String: _surveyInt(entry.value),
    };
    return SurveyResponseSummary(
      id: _surveyInt(json['id']),
      username: (json['username'] ?? '').toString(),
      scanId: _surveyIntOrNull(json['scan_id']),
      submittedAt: DateTime.tryParse((json['submitted_at'] ?? '').toString()),
      ratings: ratings,
      comment: json['comment']?.toString(),
    );
  }
}

class SurveyAnalytics {
  const SurveyAnalytics({
    required this.eligibleCohortCount,
    required this.cohortLimit,
    required this.totalSubmissions,
    required this.responseRatePercent,
    required this.surveyActive,
    required this.questions,
    required this.recentResponses,
  });

  final int eligibleCohortCount;
  final int cohortLimit;
  final int totalSubmissions;
  final double responseRatePercent;
  final bool surveyActive;
  final List<SurveyQuestionAnalytics> questions;
  final List<SurveyResponseSummary> recentResponses;

  SurveyAnalytics copyWith({bool? surveyActive}) {
    return SurveyAnalytics(
      eligibleCohortCount: eligibleCohortCount,
      cohortLimit: cohortLimit,
      totalSubmissions: totalSubmissions,
      responseRatePercent: responseRatePercent,
      surveyActive: surveyActive ?? this.surveyActive,
      questions: questions,
      recentResponses: recentResponses,
    );
  }

  factory SurveyAnalytics.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(
      Object? value,
      T Function(Map<String, dynamic>) parseItem,
    ) {
      if (value is! List) return const [];
      return value
          .whereType<Map>()
          .map((item) => parseItem(Map<String, dynamic>.from(item)))
          .toList();
    }

    return SurveyAnalytics(
      eligibleCohortCount: _surveyInt(json['eligible_cohort_count']),
      cohortLimit: _surveyInt(json['cohort_limit'], fallback: 20),
      totalSubmissions: _surveyInt(json['total_submissions']),
      responseRatePercent: _surveyDouble(json['response_rate_percent']),
      surveyActive: json['survey_active'] == true,
      questions: parseList(json['questions'], SurveyQuestionAnalytics.fromJson),
      recentResponses: parseList(
        json['recent_responses'],
        SurveyResponseSummary.fromJson,
      ),
    );
  }
}

int _surveyInt(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

int? _surveyIntOrNull(Object? value) {
  if (value == null) return null;
  return _surveyInt(value);
}

double _surveyDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

double? _surveyDoubleOrNull(Object? value) {
  if (value == null) return null;
  return _surveyDouble(value);
}
