import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:soildex/main.dart';
import 'package:soildex/models/soil_models.dart';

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
