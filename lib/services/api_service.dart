import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/soil_sample_reading.dart';
import '../models/soil_models.dart';
import '../models/survey_models.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Talks to the FastAPI server and remembers the JWT on this device.
class ApiService {
  ApiService._();

  static final ApiService instance = ApiService._();

  static const _tokenKey = 'soildex_token';
  static const _userKey = 'soildex_user';

  String? _token;
  UserProfile? _user;
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  UserProfile? get currentUser => _user;
  Map<String, String> get authenticatedHeaders => _headers();

  /// Reads the saved token. Confirms it with /auth/me when the server answers.
  Future<UserProfile?> restoreSession() async {
    final savedToken = await _prefs.getString(_tokenKey);
    final savedUser = await _prefs.getString(_userKey);
    if (savedToken == null || savedToken.isEmpty) {
      return null;
    }
    _token = savedToken;
    if (savedUser != null) {
      try {
        _user = UserProfile.fromJson(
          jsonDecode(savedUser) as Map<String, dynamic>,
        );
      } on FormatException {
        _user = null;
      }
    }
    try {
      final user = await fetchMe();
      await _rememberUser(user);
      return user;
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await clearSession();
        return null;
      }
      return _user;
    }
  }

  Future<UserProfile> register({
    required String username,
    required String email,
    required String password,
  }) async {
    await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/register'),
        headers: _headers(auth: false),
        body: jsonEncode({
          'username': username,
          'email': email,
          'password': password,
        }),
      ),
      endSessionOn401: false,
    );
    return login(username: username, password: password);
  }

  Future<UserProfile> login({
    required String username,
    required String password,
  }) async {
    final response = await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/auth/login'),
        headers: _headers(auth: false),
        body: jsonEncode({'username': username, 'password': password}),
      ),
      endSessionOn401: false,
    );
    await _storeAuth(_decodeMap(response));
    return fetchMe();
  }

  Future<UserProfile> fetchMe() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/auth/me'),
        headers: _headers(),
      ),
    );
    final user = UserProfile.fromJson(_decodeMap(response));
    await _rememberUser(user);
    return user;
  }

  Future<Map<String, dynamic>> rateSoil({
    required SoilSampleReading reading,
    required String plantKey,
    bool submitForReview = false,
  }) async {
    final response = await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/rate-soil'),
        headers: _headers(),
        body: jsonEncode({
          ...reading.toApiPayload(submitForReview: submitForReview),
          'plant': plantKey,
        }),
      ),
    );
    final data = _decodeMap(response);
    if (data['error'] != null) {
      throw ApiException(data['error'].toString());
    }
    return data;
  }

  Future<List<SoilScanRecord>> fetchScans() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/scans'),
        headers: _headers(),
      ),
    );
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException('Unexpected scan list from the server.');
    }
    return body
        .map((item) => SoilScanRecord.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<PageResult<SoilScanRecord>> fetchScansPage({
    int page = 1,
    int pageSize = 10,
  }) {
    return _fetchPage(
      '/scans',
      page: page,
      pageSize: pageSize,
      parseItem: SoilScanRecord.fromJson,
    );
  }

  Future<CropCatalog> fetchCropCatalog() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/crops'),
        headers: _headers(),
      ),
    );
    return CropCatalog.fromJson(_decodeMap(response));
  }

  Future<SurveyStatus> fetchSurveyStatus() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/survey/status'),
        headers: _headers(),
      ),
    );
    return SurveyStatus.fromJson(_decodeMap(response));
  }

  Future<void> dismissSurvey() async {
    await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/survey/dismiss'),
        headers: _headers(),
      ),
    );
  }

  Future<void> submitSurveyResponse({
    required Map<String, int> ratings,
    String? comment,
  }) async {
    final response = await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/survey/responses'),
        headers: _headers(),
        body: jsonEncode({...ratings, 'comment': comment}),
      ),
    );
    if (_decodeMap(response)['submitted'] != true) {
      throw const ApiException('The survey response was not saved.');
    }
  }

  Future<SurveyAnalytics> fetchSurveyAnalytics() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/survey/analytics'),
        headers: _headers(),
      ),
    );
    return SurveyAnalytics.fromJson(_decodeMap(response));
  }

  Future<bool> updateSurveyAcceptance(bool accepted) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/admin/survey/settings'),
        headers: _headers(),
        body: jsonEncode({'accept_new_survey_responses': accepted}),
      ),
    );
    final data = _decodeMap(response);
    if (data['accept_new_survey_responses'] != accepted) {
      throw const ApiException('The survey setting update was not confirmed.');
    }
    return accepted;
  }

  Future<List<CropRanking>> fetchCropRankings(int scanId) async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/scans/$scanId/crop-rankings'),
        headers: _headers(),
      ),
    );
    final data = _decodeMap(response);
    final rankings = data['rankings'];
    if (rankings is! List) {
      throw const ApiException('Unexpected crop ranking data from the server.');
    }
    return rankings
        .map((item) => CropRanking.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<SoilScanRecord> submitScanForReview(int scanId) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/scans/$scanId/submit-for-review'),
        headers: _headers(),
      ),
    );
    return SoilScanRecord.fromJson(_decodeMap(response));
  }

  Future<PageResult<SoilScanRecord>> fetchPendingReviews({
    int page = 1,
    int pageSize = 12,
    String? search,
  }) {
    return _fetchPage(
      '/expert/scans/pending',
      page: page,
      pageSize: pageSize,
      search: search,
      parseItem: SoilScanRecord.fromJson,
    );
  }

  Future<NotificationFeed> fetchNotifications() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/notifications'),
        headers: _headers(),
      ),
    );
    return NotificationFeed.fromJson(_decodeMap(response));
  }

  Future<SoilNotification> markNotificationRead(int notificationId) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/notifications/$notificationId/read'),
        headers: _headers(),
      ),
    );
    return SoilNotification.fromJson(_decodeMap(response));
  }

  Future<void> markAllNotificationsRead() async {
    await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/notifications/read-all'),
        headers: _headers(),
      ),
    );
  }

  Future<IssueReport> createIssue({
    required String category,
    required String description,
    int? scanId,
  }) async {
    final response = await _send(
      () => http.post(
        Uri.parse('${ApiConfig.baseUrl}/issues'),
        headers: _headers(),
        body: jsonEncode({
          'category': category,
          'description': description,
          'scan_id': ?scanId,
        }),
      ),
    );
    return IssueReport.fromJson(_decodeMap(response));
  }

  Future<PageResult<IssueReport>> fetchIssues({
    int page = 1,
    int pageSize = 12,
    String? search,
    String? status,
  }) {
    return _fetchPage(
      '/issues',
      page: page,
      pageSize: pageSize,
      search: search,
      filters: {'status': status},
      parseItem: IssueReport.fromJson,
    );
  }

  Future<IssueReport> resolveIssue({
    required int issueId,
    required String resolutionNotes,
  }) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/issues/$issueId/resolve'),
        headers: _headers(),
        body: jsonEncode({'resolution_notes': resolutionNotes}),
      ),
    );
    return IssueReport.fromJson(_decodeMap(response));
  }

  Future<SoilScanRecord> reviewScan({
    required int scanId,
    required String status,
    String? reviewNotes,
    String? rejectionReason,
  }) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/expert/scans/$scanId/review'),
        headers: _headers(),
        body: jsonEncode({
          'status': status,
          'review_notes': reviewNotes,
          'rejection_reason': ?rejectionReason,
        }),
      ),
    );
    return SoilScanRecord.fromJson(_decodeMap(response));
  }

  Future<HeatmapData> fetchCabadbaranHeatmap({
    double radiusKm = 25,
    String? window,
    String? preset,
    DateTime? startDate,
    DateTime? endDate,
    String? month,
    String? week,
    String? crop,
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/heatmap/cabadbaran').replace(
      queryParameters: {
        'radius_km': '$radiusKm',
        'window': ?window,
        'preset': ?preset,
        'start_date': ?startDate?.toIso8601String(),
        'end_date': ?endDate?.toIso8601String(),
        'month': ?month,
        'week': ?week,
        'crop': ?crop,
      },
    );
    final response = await _send(() => http.get(uri, headers: _headers()));
    final body = _decodeBody(response);
    final responseMap = body is Map<String, dynamic> ? body : null;
    final scans = body is List
        ? body
        : responseMap?['scans'] is List
        ? responseMap!['scans'] as List<dynamic>
        : null;
    if (scans == null) {
      throw const ApiException('Unexpected heatmap data from the server.');
    }
    return HeatmapData(
      scans: scans
          .map((item) => HeatmapScan.fromJson(item as Map<String, dynamic>))
          .toList(),
      updatedAsOf: DateTime.tryParse(
        responseMap?['updated_as_of']?.toString() ?? '',
      ),
    );
  }

  Future<PageResult<UserProfile>> fetchUsers({
    int page = 1,
    int pageSize = 12,
    String? search,
    String? role,
  }) {
    return _fetchPage(
      '/admin/users',
      page: page,
      pageSize: pageSize,
      search: search,
      filters: {'role': role},
      parseItem: UserProfile.fromJson,
    );
  }

  Future<PageResult<SoilScanRecord>> fetchAdminScans({
    int page = 1,
    int pageSize = 12,
    String? search,
    String? status,
  }) {
    return _fetchPage(
      '/admin/scans',
      page: page,
      pageSize: pageSize,
      search: search,
      filters: {'status': status},
      parseItem: SoilScanRecord.fromJson,
    );
  }

  Future<SoilScanRecord> overrideScan({
    required int scanId,
    required Map<String, Object?> values,
  }) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/admin/scans/$scanId/override'),
        headers: _headers(),
        body: jsonEncode(values),
      ),
    );
    return SoilScanRecord.fromJson(_decodeMap(response));
  }

  Future<PageResult<AuditLogRecord>> fetchAuditLogs({
    int page = 1,
    int pageSize = 12,
    String? search,
    String? action,
  }) {
    return _fetchPage(
      '/admin/audit-logs',
      page: page,
      pageSize: pageSize,
      search: search,
      filters: {'action': action},
      parseItem: AuditLogRecord.fromJson,
    );
  }

  Future<AdminOverview> fetchOverview() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/overview'),
        headers: _headers(),
      ),
    );
    return AdminOverview.fromJson(_decodeMap(response));
  }

  Future<void> deleteScan(int scanId) async {
    await _send(
      () => http.delete(
        Uri.parse('${ApiConfig.baseUrl}/scans/$scanId'),
        headers: _headers(),
      ),
    );
  }

  Future<UserProfile> updateRole({
    required int userId,
    required String role,
  }) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/admin/users/$userId/role'),
        headers: _headers(),
        body: jsonEncode({'role': role}),
      ),
    );
    final user = UserProfile.fromJson(_decodeMap(response));
    if (_user?.id == user.id) {
      await _rememberUser(user);
    }
    return user;
  }

  Future<void> clearSession() async {
    _token = null;
    _user = null;
    await _prefs.remove(_tokenKey);
    await _prefs.remove(_userKey);
  }

  Future<PageResult<T>> _fetchPage<T>(
    String path, {
    required int page,
    required int pageSize,
    required T Function(Map<String, dynamic>) parseItem,
    String? search,
    Map<String, String?> filters = const {},
  }) async {
    final queryParameters = <String, String>{
      'page': '$page',
      'page_size': '$pageSize',
      if (search?.trim().isNotEmpty == true) 'search': search!.trim(),
      for (final entry in filters.entries)
        if (entry.value?.trim().isNotEmpty == true)
          entry.key: entry.value!.trim(),
    };
    final uri = Uri.parse('${ApiConfig.baseUrl}$path')
        .replace(queryParameters: queryParameters);
    final response = await _send(() => http.get(uri, headers: _headers()));
    return PageResult<T>.fromJson(
      _decodeBody(response),
      requestedPage: page,
      requestedPageSize: pageSize,
      parseItem: parseItem,
    );
  }

  Future<UserProfile> _storeAuth(Map<String, dynamic> json) async {
    final token = json['access_token']?.toString();
    final userJson = json['user'];
    if (token == null || token.isEmpty || userJson is! Map<String, dynamic>) {
      throw const ApiException('The server did not return a sign-in session.');
    }
    _token = token;
    final user = UserProfile.fromJson(userJson);
    await _prefs.setString(_tokenKey, token);
    _user = user;
    return user;
  }

  Future<void> _rememberUser(UserProfile user) async {
    _user = user;
    await _prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  Map<String, String> _headers({bool auth = true}) {
    return {
      'Content-Type': 'application/json',
      if (auth && _token != null) 'Authorization': 'Bearer $_token',
    };
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    bool endSessionOn401 = true,
  }) async {
    if (!ApiConfig.isConfigured) {
      throw const ApiException(
        'SoilDex has no valid API address. Set API_BASE_URL to the real backend origin (not an example host) and rebuild the app.',
      );
    }

    final http.Response response;
    try {
      response = await request().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ApiException(
        'The server is taking longer than usual and may be waking up. Check your connection, then tap Retry.',
      );
    } on http.ClientException {
      throw ApiException(
        'Could not connect to SoilDex. The server may be waking up or your internet connection may be unavailable. Please try again.',
      );
    }
    if (response.statusCode == 401 && endSessionOn401) {
      await clearSession();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        _errorMessage(response),
        statusCode: response.statusCode,
      );
    }
    return response;
  }

  Map<String, dynamic> _decodeMap(http.Response response) {
    final body = _decodeBody(response);
    if (body is Map<String, dynamic>) {
      return body;
    }
    throw const ApiException('Unexpected response from the server.');
  }

  Object? _decodeBody(http.Response response) {
    if (response.body.isEmpty) {
      return null;
    }
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const ApiException(
        'The server returned something that was not JSON.',
      );
    }
  }

  String _errorMessage(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map && body['detail'] != null) {
        final detail = body['detail'];
        if (detail is String && detail.isNotEmpty) {
          return detail;
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
          return first.toString();
        }
      }
      if (body is Map && body['error'] != null) {
        return body['error'].toString();
      }
    } on FormatException {
      // Fall through to the generic message.
    }
    return 'Request failed (${response.statusCode}).';
  }
}
