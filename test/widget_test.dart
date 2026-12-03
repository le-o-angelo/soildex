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
import 'package:soildex/screens/admin_survey_analytics_screen.dart';
import 'package:soildex/screens/cabadbaran_heatmap_screen.dart';
import 'package:soildex/screens/feedback_survey_screen.dart';
import 'package:soildex/screens/methodology_screen.dart';
import 'package:soildex/screens/report_screen.dart';
import 'package:soildex/screens/scan_screen.dart';
import 'package:soildex/screens/previous_logs_screen.dart';
import 'package:soildex/services/api_service.dart';
import 'package:soildex/widgets/pagination_controls.dart';
import 'package:soildex/widgets/crop_rankings_button.dart';
import 'package:soildex/widgets/soil_widgets.dart';
import 'package:soildex/widgets/survey_prompt_card.dart';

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

  testWidgets('Methodology explains ratings without claiming confidence', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MethodologyScreen()));
    await tester.pumpAndSettle();

    expect(find.text('How SoilDex evaluates soil'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.textContaining('RandomForestRegressor'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(
      find.text('Suitability is not a confidence probability'),
      findsOneWidget,
    );
    expect(find.textContaining('not probabilities'), findsOneWidget);
  });

  testWidgets('Survey accepts one Likert answer per question and submits', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    String? submittedBody;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      Navigator.push<bool>(
                        context,
                        MaterialPageRoute<bool>(
                          builder: (_) => const FeedbackSurveyScreen(),
                        ),
                      );
                    },
                    child: const Text('Open survey'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open survey'));
        await tester.pumpAndSettle();

        const prompts = [
          'It was easy to enter soil readings and pin the scan location.',
          'The crop suitability rankings and explanations were clear.',
          'The map and location controls were easy to use.',
          'SoilDex gives useful information for soil and crop decisions.',
          'Overall, I am satisfied with SoilDex.',
        ];
        for (final prompt in prompts) {
          final promptFinder = find.text(prompt);
          await tester.ensureVisible(promptFinder);
          await tester.pumpAndSettle();
          final card = find
              .ancestor(of: promptFinder, matching: find.byType(Card))
              .first;
          await tester.tap(
            find.descendant(
              of: card,
              matching: find.byTooltip('Strongly agree'),
            ),
          );
          await tester.pump();
        }

        await tester.ensureVisible(find.text('Submit feedback'));
        await tester.tap(find.text('Submit feedback'));
        await tester.pumpAndSettle();
        expect(find.text('Open survey'), findsOneWidget);
      },
      () => MockClient((request) async {
        submittedBody = request.body;
        return http.Response('{"submitted":true}', 201);
      }),
    );

    final payload = jsonDecode(submittedBody!) as Map<String, dynamic>;
    expect(payload['scan_flow_ease'], 5);
    expect(payload['ranking_clarity'], 5);
    expect(payload['map_usability'], 5);
    expect(payload['decision_usefulness'], 5);
    expect(payload['overall_satisfaction'], 5);
  });

  testWidgets('Survey invitation can be permanently dismissed', (
    WidgetTester tester,
  ) async {
    var dismissalSent = false;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SurveyPromptCard())),
        );
        await tester.pumpAndSettle();

        expect(find.text('Help improve SoilDex'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Help improve SoilDex'), findsNothing);
        expect(dismissalSent, isTrue);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/survey/status')) {
          return http.Response(
            '{"eligible":true,"survey_active":true,"available":true,'
            '"invitation_status":"pending","scan_id":17}',
            200,
          );
        }
        if (request.url.path.endsWith('/survey/dismiss')) {
          dismissalSent = request.method == 'POST';
          return http.Response('{"dismissed":true}', 200);
        }
        return http.Response('{}', 404);
      }),
    );
  });

  testWidgets('Soil parameter dialog closes cleanly on a narrow screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SoilParameterHelpButton())),
    );
    await tester.tap(find.byTooltip('About soil parameters'));
    await tester.pumpAndSettle();

    final close = find.byTooltip('Close');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).width, greaterThanOrEqualTo(40));
    expect(tester.getSize(close).height, greaterThanOrEqualTo(40));
    expect(tester.takeException(), isNull);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('Soil parameters'), findsNothing);
  });

  testWidgets('Closing the feedback survey records its dismissal', (
    WidgetTester tester,
  ) async {
    var dismissalSent = false;
    var available = true;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: SurveyPromptCard())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Take Feedback Survey'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byTooltip('Close'),
          ),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(dismissalSent, isTrue);
        expect(find.text('Help improve SoilDex'), findsNothing);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/survey/status')) {
          return http.Response(
            '{"eligible":true,"survey_active":true,"available":$available,'
            '"invitation_status":"pending","scan_id":17}',
            200,
          );
        }
        if (request.url.path.endsWith('/survey/dismiss')) {
          dismissalSent = request.method == 'POST';
          available = false;
          return http.Response('{"dismissed":true}', 200);
        }
        return http.Response('{}', 404);
      }),
    );
  });

  testWidgets('Survey analytics screen denies non-admin UI access', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AdminSurveyAnalyticsScreen()),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Admin role required to view survey analytics.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin can view and persist the survey stop control', (
    WidgetTester tester,
  ) async {
    var acceptingResponses = true;
    var updatedSetting = false;
    final userJson = {
      'id': 1,
      'username': 'soil-admin',
      'email': 'admin@example.com',
      'role': 'admin',
      'created_at': '2026-01-01T00:00:00Z',
    };

    try {
      await http.runWithClient(
        () async {
          await ApiService.instance.login(
            username: 'soil-admin',
            password: 'StrongPass1!',
          );
          await tester.pumpWidget(
            const MaterialApp(home: AdminSurveyAnalyticsScreen()),
          );
          await tester.pumpAndSettle();

          expect(find.text('Eligible cohort'), findsOneWidget);
          expect(find.text('1 / 20'), findsOneWidget);
          await tester.tap(find.text('Stop Giving Survey to New Users'));
          await tester.pumpAndSettle();

          expect(updatedSetting, isTrue);
          expect(acceptingResponses, isFalse);
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/auth/login')) {
            return http.Response(
              jsonEncode({'access_token': 'test-token', 'user': userJson}),
              200,
            );
          }
          if (request.url.path.endsWith('/auth/me')) {
            return http.Response(jsonEncode(userJson), 200);
          }
          if (request.url.path.endsWith('/admin/survey/settings')) {
            acceptingResponses =
                (jsonDecode(request.body)
                        as Map<String, dynamic>)['accept_new_survey_responses']
                    as bool;
            updatedSetting = request.method == 'PATCH';
            return http.Response(
              jsonEncode({
                'survey_active': acceptingResponses,
                'accept_new_survey_responses': acceptingResponses,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/admin/survey/analytics')) {
            return http.Response(
              jsonEncode({
                'eligible_cohort_count': 1,
                'cohort_limit': 20,
                'total_submissions': 0,
                'response_rate_percent': 0,
                'survey_active': acceptingResponses,
                'accept_new_survey_responses': acceptingResponses,
                'questions': [],
                'recent_responses': [],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );
    } finally {
      await ApiService.instance.clearSession();
    }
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

  testWidgets('My Logs requests synchronized server-paginated scans', (
    WidgetTester tester,
  ) async {
    final requests = <Uri>[];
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

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: PreviousLogsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Page 1 of 2 · 11 total'), findsOneWidget);
        expect(find.text('Crop 1'), findsOneWidget);
        expect(find.text('Crop 11'), findsNothing);
        await tester.tap(find.text('Next').first);
        await tester.pumpAndSettle();
        expect(find.text('Page 2 of 2 · 11 total'), findsNWidgets(2));
        expect(find.text('Crop 11'), findsOneWidget);
        expect(requests.map((uri) => uri.queryParameters['page']), ['1', '2']);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((request) async {
        requests.add(request.url);
        final page = int.parse(request.url.queryParameters['page']!);
        final pageItems = scans.skip((page - 1) * 10).take(10).toList();
        return http.Response(
          jsonEncode({
            'items': pageItems,
            'total': 11,
            'page': page,
            'page_size': 10,
            'total_pages': 2,
            'has_next': page == 1,
            'has_prev': page == 2,
          }),
          200,
        );
      }),
    );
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
        expect(find.text('BLE Probe Mode'), findsOneWidget);
        expect(find.text('Use Current Location'), findsOneWidget);
        expect(find.textContaining('Example:'), findsNWidgets(4));
        expect(
          find.byTooltip(
            'Soil pH measures acidity or alkalinity, which affects nutrient availability to crops.',
          ),
          findsOneWidget,
        );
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
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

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
        expect(find.byTooltip('Close'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Suitable crops, ranked'), findsNothing);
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
