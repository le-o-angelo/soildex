import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:soildex/main.dart';
import 'package:soildex/models/soil_models.dart';
import 'package:soildex/screens/auth_screen.dart';
import 'package:soildex/screens/cabadbaran_heatmap_screen.dart';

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
