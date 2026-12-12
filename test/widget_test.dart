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
    expect(find.text('Step 1 of 3'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Forum');
    expect(find.text('New discussion'), findsOneWidget);
    await tester.tap(find.byTooltip('Inbox'));
    await tester.pumpAndSettle();
    expect(find.text('Your inbox is empty.'), findsOneWidget);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Your inbox is empty.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('New discussion'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.text('Profile'), findsNothing);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    await tap('Sign out');
    expect(find.text('Sign in'), findsOneWidget);
  });
  testWidgets(
    'Visible detail updates without tapping Refresh and stops after disposal',
    (tester) async {
      var revision = 1;
      var checks = 0;
      var reads = 0;
      final api = ResidentApi(
        client: MockClient((req) async {
          final signal = req.url.path.endsWith('/changes');
          if (signal) {
            checks++;
          } else {
            reads++;
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': signal
                  ? revision.toString()
                  : {
                      'ticket': {
                        'version': revision,
                        'ticket_no': 'CS-1',
                        'title': 'Lamp',
                        'category_name': 'Lighting',
                        'priority': 'normal',
                        'zone': 'A',
                        'location_desc': 'Lobby',
                        'photo_urls': [],
                        'status': revision == 1 ? 'pending' : 'in_progress',
                      },
                      'logs': [],
                    },
            }),
            200,
          );
        }),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(MaterialApp(home: Detail(api, 1)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pending'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(checks, 1);
      final baseline = reads;
      await tester.pump(const Duration(seconds: 3));
      expect(reads, baseline);
      revision++;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('In progress'), findsOneWidget);
      final last = checks;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
      expect(checks, last);
    },
  );
  test('Repair review is distinct from confirmed completion', () {
    expect(reviewing({'acceptance_status': 'awaiting_acceptance'}), isTrue);
    expect(reviewing({'acceptance_status': 'accepted'}), isFalse);
    expect(active({'status': 'cancelled'}), isFalse);
  });
}
