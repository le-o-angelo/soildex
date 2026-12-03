import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:soildex/models/soil_sample_reading.dart';
import 'package:soildex/models/soil_models.dart';
import 'package:soildex/services/api_service.dart';
import 'package:soildex/services/ble_soil_probe_source.dart';
import 'package:soildex/services/manual_soil_probe_source.dart';
import 'package:soildex/services/soil_probe_source.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test(
    'paginated list clients parse metadata and legacy list responses',
    () async {
      Uri? requestedUri;
      await http.runWithClient(
        () async {
          final page = await ApiService.instance.fetchUsers(
            page: 2,
            pageSize: 12,
            search: 'maria',
            role: 'expert',
          );
          expect(page.items.single.username, 'maria');
          expect(page.total, 25);
          expect(page.page, 2);
          expect(page.totalPages, 3);
          expect(page.hasPrev, isTrue);
          expect(page.hasNext, isTrue);
        },
        () => MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 8,
                  'username': 'maria',
                  'email': 'maria@example.com',
                  'role': 'expert',
                },
              ],
              'total': 25,
              'page': 2,
              'page_size': 12,
              'total_pages': 3,
              'has_next': true,
              'has_prev': true,
            }),
            200,
          );
        }),
      );

      expect(requestedUri!.queryParameters, {
        'page': '2',
        'page_size': '12',
        'search': 'maria',
        'role': 'expert',
      });

      final legacyPage = PageResult<int>.fromJson(
        [
          {'id': 1},
          {'id': 2},
          {'id': 3},
        ],
        requestedPage: 2,
        requestedPageSize: 2,
        parseItem: (json) => json['id'] as int,
      );
      expect(legacyPage.items, [3]);
      expect(legacyPage.total, 3);
      expect(legacyPage.totalPages, 2);
    },
  );

  test(
    'crop catalog and rankings parse the backend grouped response',
    () async {
      final requests = <Uri>[];
      await http.runWithClient(
        () async {
          final catalog = await ApiService.instance.fetchCropCatalog();
          final rankings = await ApiService.instance.fetchCropRankings(42);

          expect(catalog.groups.map((group) => group.label), [
            'Cereals',
            'Legumes',
            'Vegetables',
          ]);
          expect(catalog.crops.first.name, 'Palay (Paddy Rice)');
          expect(rankings.single.rank, 1);
          expect(rankings.single.categoryLabel, 'Cereal');
          expect(rankings.single.suitabilityScore, 96.5);
        },
        () => MockClient((request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/crops')) {
            return http.Response(
              jsonEncode({
                'groups': [
                  {
                    'plant_category': 'cereal',
                    'crops': [
                      {
                        'id': 'palay',
                        'name': 'Palay (Paddy Rice)',
                        'plant_category': 'cereal',
                        'note': 'Likes moist soil.',
                      },
                    ],
                  },
                  {'plant_category': 'legume', 'crops': []},
                  {'plant_category': 'vegetable', 'crops': []},
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'scan_id': 42,
              'rankings': [
                {
                  'rank': 1,
                  'crop_id': 'palay',
                  'name': 'Palay (Paddy Rice)',
                  'plant_category': 'cereal',
                  'suitability_score': 96.5,
                  'grade': 'A',
                  'reason': 'Optimal pH and moisture',
                },
              ],
            }),
            200,
          );
        }),
      );

      expect(requests, hasLength(2));
      expect(requests.last.path, '/scans/42/crop-rankings');
    },
  );

  test('soil-only saved scan uses the overall result and readable label', () {
    final scan = SoilScanRecord.fromJson({
      'id': 42,
      'crop_type': 'soil_only',
      'overall_grade': 'B',
      'overall_score': 81.5,
      'result': {'grade': 'B', 'rating_percent': 81.5},
    });

    expect(scan.cropName, 'No Plant — Soil Analysis Only');
    expect(scan.cropType, 'soil_only');
    expect(scan.generalGrade, 'B');
    expect(scan.generalRatingPercent, 81.5);
  });

  test('heatmap crop filter is sent and suitability is parsed', () async {
    Uri? requestedUri;
    await http.runWithClient(
      () async {
        final heatmap = await ApiService.instance.fetchCabadbaranHeatmap(
          crop: 'kamote',
        );
        expect(heatmap.scans.single.cropSuitability?.cropId, 'kamote');
        expect(heatmap.scans.single.cropSuitability?.suitabilityScore, 88.2);
      },
      () => MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          jsonEncode({
            'scans': [
              {
                'id': 42,
                'latitude': 9.1228,
                'longitude': 125.5347,
                'grade': 'A',
                'score': 88.2,
                'overall_grade': 'B',
                'overall_score': 81.5,
                'ph': 6.2,
                'ec': 0.6,
                'moisture': 48,
                'temperature': 28,
                'crop_suitability': {
                  'crop_id': 'kamote',
                  'suitability_score': 88.2,
                  'grade': 'A',
                  'reason': 'Optimal pH and moisture',
                },
                'crop_ratings': {
                  'kamote': {
                    'name': 'Kamote (Sweet Potato / Tops)',
                    'score': 88.2,
                    'grade': 'A',
                    'plant_category': 'vegetable',
                    'summary': 'Optimal pH and moisture',
                  },
                },
              },
            ],
            'updated_as_of': '2026-12-03T03:42:00Z',
          }),
          200,
        );
      }),
    );

    expect(requestedUri?.queryParameters['crop'], 'kamote');
  });

  test('scan record reads persisted backend grade and review fields', () {
    final scan = SoilScanRecord.fromJson({
      'id': 42,
      'user_id': 9,
      'plant': 'palay',
      'ph': 5.8,
      'ec': 0.6,
      'moisture': 48,
      'temperature': 28,
      'submission_status': 'pending_review',
      'latitude': 9.1228,
      'longitude': 125.5347,
      'crop_ratings': {
        'palay': {
          'name': 'Palay (Paddy Rice)',
          'score': 91,
          'grade': 'A',
          'plant_category': 'cereal',
          'summary': 'Optimal pH and moisture',
        },
      },
      'review_notes': 'Check the reported EC value.',
      'reviewed_at': '2026-12-03T02:05:00+00:00',
      'owner_name': 'field_user',
      'owner_email': 'field_user@example.com',
      'created_at': '2026-12-03T02:00:00+00:00',
      'result': {
        'grade': 'A',
        'rating_percent': 91,
        'general_grade': 'B',
        'general_rating_percent': 76,
        'remediation_tip': 'Keep monitoring.',
      },
    });

    expect(scan.cropName, 'palay');
    expect(scan.generalGrade, 'B');
    expect(scan.generalRatingPercent, 76);
    expect(scan.cropRelativeGrade, 'A');
    expect(scan.cropRelativePercent, 91);
    expect(scan.status, 'pending_review');
    expect(scan.latitude, 9.1228);
    expect(scan.longitude, 125.5347);
    expect(scan.reviewNotes, 'Check the reported EC value.');
    expect(scan.reviewedAt, isNotNull);
    expect(scan.ownerName, 'field_user');
    expect(scan.ownerEmail, 'field_user@example.com');
    expect(scan.cropRatings['palay']?.score, 91);
    expect(scan.cropRatings['palay']?.summary, 'Optimal pH and moisture');
  });

  test('heatmap scan parses its coordinates and score', () {
    final scan = HeatmapScan.fromJson({
      'id': 42,
      'latitude': 9.1228,
      'longitude': 125.5347,
      'grade': 'A',
      'score': 91,
      'ph': 6.5,
      'ec': 0.6,
      'moisture': 48,
      'temperature': 28,
      'crop_ratings': {
        'kamote': {
          'name': 'Kamote (Sweet Potato / Tops)',
          'score': 88.2,
          'grade': 'A',
          'plant_category': 'vegetable',
          'summary': 'Optimal pH and moisture',
        },
      },
      'review_notes': 'Verified with the field reading.',
    });

    expect(scan.latitude, 9.1228);
    expect(scan.longitude, 125.5347);
    expect(scan.score, 91);
    expect(scan.grade, 'A');
    expect(scan.reviewNotes, 'Verified with the field reading.');
    expect(scan.cropRatings['kamote']?.score, 88.2);
  });

  test('admin scan records retain submitter attribution', () {
    final scan = SoilScanRecord.fromJson({
      'id': 42,
      'submitter_username': 'field_user',
      'submitter_email': 'field_user@example.com',
    });

    expect(scan.ownerName, 'field_user');
    expect(scan.ownerEmail, 'field_user@example.com');
  });

  test('audit log records parse transaction details', () {
    final entry = AuditLogRecord.fromJson({
      'id': 7,
      'actor_id': 3,
      'actor_email': 'admin@example.com',
      'actor_role': 'admin',
      'action': 'ADMIN_SCAN_OVERRIDE',
      'target_type': 'soil_scan',
      'target_id': 42,
      'details': '{"before":{"ph":5.1},"after":{"ph":6.2}}',
      'created_at': '2026-12-03T02:05:00+00:00',
    });

    expect(entry.actorEmail, 'admin@example.com');
    expect(entry.action, 'ADMIN_SCAN_OVERRIDE');
    expect(entry.targetId, 42);
    expect(entry.details, contains('"before"'));
    expect(entry.createdAt, DateTime.parse('2026-12-03T02:05:00+00:00'));
  });

  test('only personal scans with valid coordinates can be resubmitted', () {
    final personalScan = SoilScanRecord.fromJson({
      'id': 42,
      'submission_status': 'personal_only',
      'latitude': 9.1228,
      'longitude': 125.5347,
    });
    final scanWithoutCoordinates = SoilScanRecord.fromJson({
      'id': 43,
      'submission_status': 'personal_only',
    });
    final alreadyPending = SoilScanRecord.fromJson({
      'id': 44,
      'submission_status': 'pending_review',
      'latitude': 9.1228,
      'longitude': 125.5347,
    });
    final invalidCoordinates = SoilScanRecord.fromJson({
      'id': 45,
      'submission_status': 'personal_only',
      'latitude': 91,
      'longitude': 125.5347,
    });

    expect(personalScan.canSubmitForReview, isTrue);
    expect(scanWithoutCoordinates.canSubmitForReview, isFalse);
    expect(alreadyPending.canSubmitForReview, isFalse);
    expect(invalidCoordinates.canSubmitForReview, isFalse);
  });

  test('reading creates a rate-soil payload with optional coordinates', () {
    final reading = SoilSampleReading(
      ph: 6.5,
      ec: 1.2,
      moisture: 45,
      temperature: 24,
      latitude: 9.1228,
      longitude: 125.5347,
    );

    expect(reading.source, SoilSampleSource.manual);
    expect(reading.capturedAt, isA<DateTime>());
    expect(reading.toApiPayload(), {
      'ph': 6.5,
      'ec': 1.2,
      'moisture': 45,
      'temperature': 24,
      'latitude': 9.1228,
      'longitude': 125.5347,
      'submit_for_review': false,
    });
  });

  test('reading rejects invalid values and review without coordinates', () {
    expect(
      () => SoilSampleReading(ph: 14.1, ec: 1, moisture: 50, temperature: 20),
      throwsArgumentError,
    );

    final reading = SoilSampleReading(
      ph: 6,
      ec: 1,
      moisture: 50,
      temperature: 20,
    );
    expect(
      () => reading.toApiPayload(submitForReview: true),
      throwsArgumentError,
    );
    expect(
      () => SoilSampleReading(
        ph: double.nan,
        ec: 1,
        moisture: 50,
        temperature: 20,
      ),
      throwsArgumentError,
    );
    expect(
      () => SoilSampleReading(
        ph: 6,
        ec: 1,
        moisture: 50,
        temperature: 20,
        latitude: 9.12,
      ),
      throwsArgumentError,
    );
  });

  test(
    'manual source validates, emits, and returns its latest reading',
    () async {
      final source = ManualSoilProbeSource();
      final connectionStates = StreamIterator(source.connectionState);
      expect(await connectionStates.moveNext(), isTrue);
      expect(connectionStates.current, ProbeConnectionState.connected);

      final disconnected = connectionStates.moveNext();
      await source.disconnect();
      expect(await disconnected, isTrue);
      expect(connectionStates.current, ProbeConnectionState.disconnected);

      final connected = connectionStates.moveNext();
      await source.connect();
      expect(await connected, isTrue);
      expect(connectionStates.current, ProbeConnectionState.connected);

      final nextReading = source.readings.first;
      final reading = source.submitReading(
        ph: 6.5,
        ec: 1.2,
        moisture: 45,
        temperature: 24,
      );

      expect(source.sourceType, 'manual');
      expect(await nextReading, same(reading));
      expect(await source.readOnce(), same(reading));
      expect(reading.source, SoilSampleSource.manual);
      await connectionStates.cancel();
      await source.dispose();
    },
  );

  test('BLE source is unavailable until a packet format is defined', () async {
    final source = BleSoilProbeSource();

    expect(source.sourceType, 'ble_probe');
    expect(
      await source.connectionState.first,
      ProbeConnectionState.unavailable,
    );
    expect(
      BleSoilProbeSource.unavailableMessage,
      'BLE probe not paired yet — using manual entry',
    );
    expect(await source.readOnce(), isNull);
    expect(() => source.parseBlePayload([1]), throwsUnsupportedError);
  });
}
