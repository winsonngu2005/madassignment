import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:community_service_app/live/resident.dart';
import 'package:community_service_app/live/api.dart';

void main() {
  testWidgets('Resident auth, navigation, report validation and logout', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = ResidentApi(
      client: MockClient((req) async {
        final Object data = switch (req.url.path) {
          '/api/v1/auth/login' => {
            'id': 5,
            'name': 'Resident',
            'token': 'test',
            'email': 'r@example.test',
            'alerts': true,
          },
          '/api/v1/catalogue' => {
            'categories': [
              {'name': 'Lighting', 'id': 1},
            ],
            'zones': ['A', 'B'],
          },
          _ => [],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      }),
    );
    await tester.pumpWidget(CommunityServiceApp(client: api, restore: false));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await tap('Sign in');
    expect(find.textContaining('Enter a valid email'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'r@example.test');
    await tester.enterText(find.byType(TextFormField).last, 'abcdefgh');
    await tap('Sign in');
    expect(find.text('Hello, Resident'), findsOneWidget);
    await tap('My reports');
    expect(find.text('No reports match this view.'), findsOneWidget);
    await tap('Report');
    await tap('Continue');
    expect(find.text('Select a category.'), findsOneWidget);
    await tap('Lighting');
    await tap('Continue');
    expect(find.text('Zone B'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Forum');
    expect(find.text('New discussion'), findsOneWidget);
    await tap('Profile');
    await tap('Sign out');
    expect(find.text('Sign in'), findsOneWidget);
  });
  test('Repair review is distinct from confirmed completion', () {
    expect(reviewing({'acceptance_status': 'awaiting_acceptance'}), isTrue);
    expect(reviewing({'acceptance_status': 'accepted'}), isFalse);
    expect(active({'status': 'cancelled'}), isFalse);
  });
}
