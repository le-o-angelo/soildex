import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:soildex/main.dart';
import 'package:soildex/models/mock_data.dart';
import 'package:soildex/models/soil_models.dart';
import 'package:soildex/screens/auth_screen.dart';
import 'package:soildex/screens/cabadbaran_heatmap_screen.dart';
import 'package:soildex/screens/report_screen.dart';
import 'package:soildex/screens/scan_screen.dart';
import 'package:soildex/screens/previous_logs_screen.dart';
import 'package:soildex/widgets/pagination_controls.dart';
import 'package:soildex/widgets/crop_rankings_button.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('Sign-in screen is shown when no session exists', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SoilDexApp());
    await tester.pumpAndSettle();

    expect(find.text('SoilDex'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    await tester.tap(find.text('New to SoilDex? Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Create your SoilDex account'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
  });

  testWidgets('Registration enforces password security and matching', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(480, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      const MaterialApp(home: AuthScreen(initialRegister: true)),
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'field_user');
    await tester.enterText(fields.at(1), 'farmer@example.com');
    await tester.enterText(fields.at(2), 'weak');
    await tester.enterText(fields.at(3), 'weak');
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Password must include'), findsOneWidget);
    expect(find.text('At least 1 uppercase letter'), findsOneWidget);

    await tester.enterText(fields.at(2), 'StrongPass1!');
    await tester.enterText(fields.at(3), 'StrongPass1?');
    await tester.tap(find.text('Create Account'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);
  });

  testWidgets('Heatmap filters do not overflow on a narrow screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(240, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: const [CabadbaranHeatmapScreen(embedded: true)],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Month'), findsOneWidget);
        expect(find.text('Filter by Plant'), findsOneWidget);
        expect(find.byTooltip('Previous period'), findsOneWidget);
        expect(find.byTooltip('Next period'), findsOneWidget);

        final weekTop = tester.getTopLeft(find.text('Week')).dy;
        final mapParameterTop = tester
            .getTopLeft(find.text('Map parameter'))
            .dy;
        final plantFilterTop = tester
            .getTopLeft(find.text('Filter by Plant'))
            .dy;
        expect(
          tester.getTopLeft(find.text('Timeline')).dy,
          lessThan(tester.getTopLeft(find.text('Month')).dy),
        );
        expect(tester.getTopLeft(find.text('Month')).dy, lessThan(weekTop));
        expect(
          tester.getTopLeft(find.byTooltip('Previous period')).dx,
          greaterThan(tester.getTopLeft(find.text('Week')).dx),
        );
        expect(mapParameterTop, greaterThan(weekTop));
        expect(plantFilterTop, greaterThan(mapParameterTop));
        expect(tester.takeException(), isNull);
      },
      () => MockClient(
        (_) async => http.Response(
          '{"scans":[],"updated_as_of":"2026-12-03T03:42:00Z"}',
          200,
        ),
      ),
    );
  });

  testWidgets('Embedded heatmap supports click-and-drag panning', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [const CabadbaranHeatmapScreen(embedded: true)],
              ),
            ),
          ),
        );
        final mapFinder = find.byType(FlutterMap);
        await tester.ensureVisible(mapFinder);
        await tester.pumpAndSettle();
        final mapController = tester
            .widget<FlutterMap>(mapFinder)
            .mapController!;
        final initialCenter = mapController.camera.center;

        await tester.drag(mapFinder, const Offset(100, 0));
        await tester.pumpAndSettle();

        expect(mapController.camera.center, isNot(initialCenter));
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/heatmap/cabadbaran')) {
          return http.Response(
            '{"scans":[],"updated_as_of":"2026-12-03T03:42:00Z"}',
            200,
          );
        }
        if (request.url.path.endsWith('/crops')) {
          return http.Response('{"groups":[]}', 200);
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('Previous and next pagination controls stay synchronized', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var page = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              children: [
                for (var index = 0; index < 2; index++) ...[
                  PaginationControls(
                    page: page,
                    totalPages: 3,
                    total: 27,
                    hasNext: page < 3,
                    hasPrev: page > 1,
                    loading: false,
                    onPageChanged: (nextPage) {
                      setState(() => page = nextPage);
                    },
                  ),
                  if (index == 0) const SizedBox(height: 500),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Page 1 of 3 · 27 total'), findsNWidgets(2));
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Previous').first,
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Next').first);
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3 · 27 total'), findsNWidgets(2));
    await tester.tap(find.text('Next').first);
    await tester.pumpAndSettle();
    expect(find.text('Page 3 of 3 · 27 total'), findsNWidgets(2));
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Next').last,
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Logs pages the fetched scans without changing the API', (
    WidgetTester tester,
  ) async {
    final scans = [
      for (var id = 1; id <= 11; id++)
        {
          'id': id,
          'user_id': 3,
          'crop_name': 'Crop $id',
          'crop_type': 'crop_$id',
          'ph': 6.2,
          'ec': 0.5,
          'moisture': 34,
          'temperature': 26,
          'visual_soil_class': 'Loam',
          'overall_grade': 'B',
          'overall_score': 80,
          'crop_relative_grade': 'B',
          'crop_relative_percent': 80,
          'remediation_tip': 'Keep monitoring.',
          'created_at': '2026-12-03T00:00:00Z',
          'submission_status': 'personal_only',
        },
    ];

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: PreviousLogsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Page 1 of 2 · 11 total'), findsOneWidget);
      expect(find.text('Crop 1'), findsOneWidget);
      expect(find.text('Crop 11'), findsNothing);
      await tester.tap(find.text('Next').first);
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 2 · 11 total'), findsNWidgets(2));
      expect(find.text('Crop 11'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => MockClient((_) async => http.Response(jsonEncode(scans), 200)));
  });

  testWidgets('New scan defaults to soil-only and loads grouped crop options', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: ScanScreen()));
        await tester.pumpAndSettle();

        expect(find.text('No Plant — Soil Analysis Only'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();

        expect(find.text('Cereals'), findsOneWidget);
        expect(find.text('Mais (Corn)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/crops')) {
          return http.Response(
            '{"groups":[{"plant_category":"cereal","crops":[{"id":"mais","name":"Mais (Corn)","plant_category":"cereal","note":"Well-drained soil."}]},{"plant_category":"legume","crops":[]},{"plant_category":"vegetable","crops":[]}]}',
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('Coordinate picker zooms and updates coordinates while panning', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: ScanScreen()));
        await tester.pumpAndSettle();

        final zoomIn = find.byTooltip('Zoom in');
        await tester.ensureVisible(zoomIn);
        await tester.tap(zoomIn);
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(4), '9.123000');
        await tester.enterText(fields.at(5), '125.535000');
        await tester.pumpAndSettle();
        final longitudeField = tester.widget<TextFormField>(fields.at(5));
        final longitudeBeforePan = longitudeField.controller!.text;
        expect(
          tester.widget<TextFormField>(fields.at(4)).controller!.text,
          isNotEmpty,
        );

        await tester.ensureVisible(find.text('Unlock Map Pan'));
        await tester.tap(find.text('Unlock Map Pan'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(FlutterMap), const Offset(60, 0));
        await tester.pumpAndSettle();

        expect(
          tester.widget<TextFormField>(fields.at(5)).controller!.text,
          isNot(longitudeBeforePan),
        );
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/crops')) {
          return http.Response(
            '{"groups":[{"plant_category":"cereal","crops":[]}]}',
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('Scan inputs use available width on desktop', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(home: ScanScreen()));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      final phField = fields.at(0);
      final ecField = fields.at(1);
      expect(tester.getSize(phField).width, greaterThan(400));
      expect(
        tester.getTopLeft(ecField).dx,
        greaterThan(tester.getTopLeft(phField).dx),
      );
      expect(tester.takeException(), isNull);
    }, () => MockClient((_) async => http.Response('{}', 200)));
  });

  testWidgets('Crop ranking sheet shows category, score, and reason', (
    WidgetTester tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: CropRankingsButton(scanId: 42)),
          ),
        );
        await tester.tap(find.text('Compare Suitable Crops (Ranked)'));
        await tester.pumpAndSettle();

        expect(find.text('Palay (Paddy Rice)'), findsOneWidget);
        expect(find.text('Cereal'), findsOneWidget);
        expect(find.text('Optimal pH and moisture'), findsOneWidget);
        expect(find.textContaining('96.5%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        return http.Response(
          '{"scan_id":42,"rankings":[{"rank":1,"crop_id":"palay","name":"Palay (Paddy Rice)","plant_category":"cereal","suitability_score":96.5,"grade":"A","reason":"Optimal pH and moisture"}]}',
          200,
        );
      }),
    );
  });

  testWidgets('Crop rankings use stored ratings without a rankings request', (
    WidgetTester tester,
  ) async {
    var rankingsRequested = false;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CropRankingsButton(
                scanId: 42,
                cropRatings: {
                  'palay': const CropRating(
                    cropId: 'palay',
                    name: 'Palay (Paddy Rice)',
                    score: 91.4,
                    grade: 'A',
                    plantCategory: 'cereal',
                    summary: 'Optimal pH and moisture',
                  ),
                  'kamote': const CropRating(
                    cropId: 'kamote',
                    name: 'Kamote (Sweet Potato / Tops)',
                    score: 76,
                    grade: 'B',
                    plantCategory: 'vegetable',
                    summary: 'Suitable moisture range',
                  ),
                },
              ),
            ),
          ),
        );
        await tester.tap(find.text('Compare Suitable Crops (Ranked)'));
        await tester.pumpAndSettle();

        expect(find.text('Palay (Paddy Rice)'), findsOneWidget);
        expect(find.text('#1'), findsOneWidget);
        expect(find.textContaining('91.4%'), findsOneWidget);
        expect(rankingsRequested, isFalse);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/crop-rankings')) {
          rankingsRequested = true;
        }
        return http.Response('{}', 200);
      }),
    );
  });

  testWidgets('Scan report switches crop ratings locally', (
    WidgetTester tester,
  ) async {
    final scan = SoilScan(
      scanId: 42,
      cropId: 'soil_only',
      cropName: 'No Plant — Soil Analysis Only',
      scannedAt: DateTime(2026, 12, 3),
      ph: 6.2,
      ec: 0.5,
      moisture: 34,
      temperature: 26,
      visualSoilClass: 'Not captured',
      generalGrade: 'B',
      cropRelativeGrade: 'B',
      remediationTip: 'Keep monitoring.',
      cropRatings: {
        'palay': const CropRating(
          cropId: 'palay',
          name: 'Palay (Paddy Rice)',
          score: 90,
          grade: 'A',
          plantCategory: 'cereal',
          summary: 'Optimal pH and moisture',
        ),
      },
    );
    expect(scan.cropRatings, isNotEmpty);
    await tester.pumpWidget(MaterialApp(home: ReportScreen(scan: scan)));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Compare a crop for this soil'), findsOneWidget);
    final cropSelector = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(cropSelector);
    await tester.tap(cropSelector);
    await tester.pumpAndSettle();
    expect(find.text('Palay (Paddy Rice)'), findsOneWidget);
    await tester.tap(find.text('Palay (Paddy Rice)').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('90.0% · Grade A'), findsOneWidget);
    expect(find.text('Optimal pH and moisture'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Log report shows its approval status and location fallback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SoilScan makeScan({double? latitude, double? longitude, String? status}) =>
        SoilScan(
          scanId: 7,
          cropId: 'palay',
          cropName: 'Palay',
          scannedAt: DateTime(2026, 12, 3),
          ph: 6.2,
          ec: 0.5,
          moisture: 34,
          temperature: 26,
          visualSoilClass: 'Loam',
          generalGrade: 'B',
          cropRelativeGrade: 'A',
          remediationTip: 'Keep monitoring.',
          status: status,
          latitude: latitude,
          longitude: longitude,
        );

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ReportScreen(
            scan: makeScan(
              latitude: 9.1228,
              longitude: 125.5347,
              status: 'approved',
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Log location'));
      await tester.pumpAndSettle();

      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Scan #7 · Palay'), findsOneWidget);
      expect(find.byTooltip('Zoom in'), findsOneWidget);
      expect(find.byTooltip('Zoom out'), findsOneWidget);
      expect(find.byTooltip('Reset map'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(home: ReportScreen(scan: makeScan())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pending / unapproved'), findsOneWidget);
      expect(find.text('Location unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => MockClient((_) async => http.Response('', 404)));
  });

  testWidgets('Heatmap plant selection uses precomputed ratings locally', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var heatmapRequests = 0;

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: const [CabadbaranHeatmapScreen(embedded: true)],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(heatmapRequests, 1);

        await tester.tap(find.text('None (General Soil Rating)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kamote (Sweet Potato / Tops)').last);
        await tester.pumpAndSettle();

        expect(heatmapRequests, 1);
        expect(
          find.text('Kamote (Sweet Potato / Tops) Suitability'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/crops')) {
          return http.Response(
            '{"groups":[{"plant_category":"cereal","crops":[]},{"plant_category":"legume","crops":[]},{"plant_category":"vegetable","crops":[{"id":"kamote","name":"Kamote (Sweet Potato / Tops)","plant_category":"vegetable","note":"Well-drained soil."}]}]}',
            200,
          );
        }
        if (request.url.path.endsWith('/heatmap/cabadbaran')) {
          heatmapRequests++;
          return http.Response(
            '{"scans":[{"id":42,"latitude":9.1228,"longitude":125.5347,"grade":"B","score":81,"overall_grade":"B","overall_score":81,"ph":6.2,"ec":0.5,"moisture":34,"temperature":26,"crop_ratings":{"kamote":{"name":"Kamote (Sweet Potato / Tops)","score":92,"grade":"A","plant_category":"vegetable","summary":"Optimal pH and moisture"}}}],"updated_as_of":"2026-12-03T03:42:00Z"}',
            200,
          );
        }
        return http.Response('{}', 200);
      }),
    );
  });

  test('UserProfile reads the FastAPI current-user fields', () {
    final user = UserProfile.fromJson({
      'id': 17,
      'username': 'field_user',
      'email': 'farmer@example.com',
      'role': 'farmer',
    });

    expect(user.id, 17);
    expect(user.username, 'field_user');
    expect(user.email, 'farmer@example.com');
    expect(user.role, 'farmer');
  });
}
