import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/soil_sample_reading.dart';
import '../models/soil_models.dart';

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

  Future<SoilScanRecord> submitScanForReview(int scanId) async {
    final response = await _send(
      () => http.patch(
        Uri.parse('${ApiConfig.baseUrl}/scans/$scanId/submit-for-review'),
        headers: _headers(),
      ),
    );
    return SoilScanRecord.fromJson(_decodeMap(response));
  }

  Future<List<SoilScanRecord>> fetchPendingReviews() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/expert/scans/pending'),
        headers: _headers(),
      ),
    );
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException(
        'Unexpected pending review list from the server.',
      );
    }
    return body
        .map((item) => SoilScanRecord.fromJson(item as Map<String, dynamic>))
        .toList();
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

  Future<List<IssueReport>> fetchIssues() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/issues'),
        headers: _headers(),
      ),
    );
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException('Unexpected issue list from the server.');
    }
    return body
        .map((item) => IssueReport.fromJson(item as Map<String, dynamic>))
        .toList();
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

  Future<List<UserProfile>> fetchUsers() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/users'),
        headers: _headers(),
      ),
    );
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException('Unexpected user list from the server.');
    }
    return body
        .map((item) => UserProfile.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<SoilScanRecord>> fetchAdminScans() async {
    final response = await _send(
      () => http.get(
        Uri.parse('${ApiConfig.baseUrl}/admin/scans'),
        headers: _headers(),
      ),
    );
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException('Unexpected admin scan list from the server.');
    }
    return body
        .map((item) => SoilScanRecord.fromJson(item as Map<String, dynamic>))
        .toList();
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

  Future<List<AuditLogRecord>> fetchAuditLogs({int limit = 1000}) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/admin/audit-logs')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await _send(() => http.get(uri, headers: _headers()));
    final body = _decodeBody(response);
    if (body is! List) {
      throw const ApiException('Unexpected audit log list from the server.');
    }
    return body
        .map((item) => AuditLogRecord.fromJson(item as Map<String, dynamic>))
        .toList();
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
    final http.Response response;
    try {
      response = await request().timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ApiException('The SoilDex server took too long to respond.');
    } on http.ClientException {
      throw ApiException(
        'Cannot reach the SoilDex server at ${ApiConfig.baseUrl}. Start it from the backend folder.',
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
