import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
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
      final destination = find.byTooltip(text);
      await tester.tap(
        const ['Home', 'My reports', 'Report', 'Forum'].contains(text) &&
                destination.evaluate().isNotEmpty
            ? destination.last
            : find.text(text).last,
      );
      await tester.pumpAndSettle();
    }

    final emailField = find.widgetWithText(TextFormField, 'Email');
    final passwordField = find.widgetWithText(TextFormField, 'Password');
    final loginHeading = find.text('Welcome back');
    final headingTop = tester.getTopLeft(loginHeading).dy;
    await tester.showKeyboard(emailField);
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 400);
    await tester.pumpAndSettle();
    final lift = headingTop - tester.getTopLeft(loginHeading).dy;
    expect(lift, inExclusiveRange(0, 320));
    expect(tester.getBottomRight(emailField).dy, lessThan(380));
    expect(tester.getBottomRight(passwordField).dy, lessThan(380));
    await tester.tap(passwordField);
    await tester.pumpAndSettle();
    final passwordEditor = find.descendant(
      of: passwordField,
      matching: find.byType(EditableText),
    );
    expect(
      tester.widget<EditableText>(passwordEditor).focusNode.hasFocus,
      isTrue,
    );
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(loginHeading).dy, headingTop);

    expect(tester.widget<EditableText>(passwordEditor).obscureText, isTrue);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(passwordEditor).obscureText, isFalse);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(passwordEditor).obscureText, isTrue);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);

    await tap('Sign in');
    expect(find.textContaining('Enter a valid email'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'r@example.test');
    await tester.enterText(find.byType(TextFormField).last, 'abcdefgh');
    await tap('Sign in');
    expect(find.text('Hello, Resident'), findsNothing);
    expect(find.text('Report an issue'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('My reports'), findsNothing);
    Finder navPill(String label) =>
        find.descendant(of: find.byTooltip(label), matching: find.byType(Ink));
    final homePill = navPill('Home');
    final reportsPill = navPill('My reports');
    final homeStart = tester.getCenter(homePill).dx;
    final reportsStart = tester.getSize(reportsPill).width;
    expect(tester.getSize(homePill).height, 48);
    expect(
      tester.getTopLeft(homePill).dx,
      closeTo(tester.getTopLeft(find.byTooltip('Home')).dx, .01),
    );
    expect(
      tester.getSize(find.byTooltip('Home')).height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.byTooltip('My reports'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final homeMidpoint = tester.getCenter(homePill).dx;
    final reportsMidpoint = tester.getSize(reportsPill).width;
    expect(homeMidpoint, lessThan(homeStart));
    expect(reportsMidpoint, greaterThan(reportsStart));
    await tester.pumpAndSettle();
    expect(tester.getCenter(homePill).dx, lessThan(homeMidpoint));
    expect(tester.getSize(reportsPill).width, greaterThan(reportsMidpoint));
    expect(tester.getSize(reportsPill).width, lessThanOrEqualTo(132));
    expect(find.text('Home'), findsNothing);
    final reportsLabel = find.descendant(
      of: reportsPill,
      matching: find.text('My reports'),
    );
    expect(reportsLabel, findsOneWidget);
    tester.view.physicalSize = const Size(320, 780);
    await tester.pumpAndSettle();
    final label = tester.renderObject<RenderParagraph>(reportsLabel);
    expect(label.didExceedMaxLines, isFalse);
    expect(
      tester.getTopRight(reportsLabel).dx,
      lessThan(tester.getTopRight(reportsPill).dx),
    );
    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpAndSettle();
    expect(find.text('No reports match this view.'), findsOneWidget);
    await tap('Report');
    await tap('Continue');
    expect(find.text('Select a category.'), findsOneWidget);
    await tap('Lighting');
    await tap('Continue');
    expect(find.text('Zone B'), findsOneWidget);
    final address = find.widgetWithText(TextFormField, 'Location or landmark');
    await tester.enterText(address, 'Lobby entrance');
    final pinToggle = find.widgetWithText(SwitchListTile, 'Add a map pin');
    await tester.ensureVisible(pinToggle);
    await tester.tap(pinToggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tap map to set approximate area'), findsOneWidget);
    expect(find.text('Lobby entrance'), findsOneWidget);
    await tester.ensureVisible(pinToggle);
    await tester.tap(pinToggle);
    await tester.pumpAndSettle();
    expect(find.text('Tap map to set approximate area'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 3'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Forum');
    expect(
      tester.getTopRight(navPill('Forum')).dx,
      closeTo(tester.getTopRight(find.byTooltip('Forum')).dx, .01),
    );
    expect(
      tester.getTopLeft(find.byTooltip('Report')).dx,
      greaterThan(tester.getTopRight(navPill('Forum')).dx),
    );
    expect(
      find.descendant(
        of: find.byTooltip('Report'),
        matching: find.byIcon(Icons.add_rounded),
      ),
      findsOneWidget,
    );
    final titleField = find.widgetWithText(TextFormField, 'Share something…');
    await tester.showKeyboard(titleField);
    await tester.pumpAndSettle();
    final titleInput = find.descendant(
      of: titleField,
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(titleInput).decoration?.focusedBorder,
      InputBorder.none,
    );
    expect(find.text('0/140'), findsOneWidget);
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
    expect(find.text('Share something…'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.text('Profile'), findsNothing);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    final signingOut = find.text('Signing out…');
    final loaderStyle = DefaultTextStyle.of(tester.element(signingOut)).style
        .merge(tester.widget<Text>(signingOut).style);
    expect(loaderStyle.decoration ?? TextDecoration.none, TextDecoration.none);
    await tester.pumpAndSettle();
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
                        'status': switch (revision) {
                          1 => 'pending',
                          2 => 'in_progress',
                          _ => 'cancelled',
                        },
                      },
                      'logs': [
                        if (revision == 3)
                          {
                            'from_status': 'accepted',
                            'to_status': 'cancelled',
                            'created_at': '2026-12-12T01:15:00Z',
                            'note': 'Report cancelled by resident',
                            'photo_urls': [],
                          },
                      ],
                    },
            }),
            200,
          );
        }),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(MaterialApp(home: Detail(api, 1)));
      await tester.pump();
      Finder stage(String code) => find.byKey(ValueKey(('report-stage', code)));
      bool? selected(String code) =>
          tester.widget<Semantics>(stage(code)).properties.selected;
      expect(selected('pending'), isTrue);
      expect(selected('completed'), isFalse);
      await tester.pump(const Duration(seconds: 3));
      expect(checks, 1);
      final baseline = reads;
      await tester.pump(const Duration(seconds: 3));
      expect(reads, baseline);
      revision++;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      final pulse = find.descendant(
        of: stage('in_progress'),
        matching: find.byKey(const ValueKey('current-stage-pulse')),
      );
      double scale() => tester.widget<ScaleTransition>(pulse).scale.value;
      expect(find.byKey(const ValueKey('current-stage-pulse')), findsOneWidget);
      expect(scale(), lessThan(1.02));
      await tester.pump(const Duration(milliseconds: 850));
      expect(scale(), greaterThan(1.12));
      await tester.pump(const Duration(milliseconds: 850));
      expect(scale(), lessThan(1.02));
      await tester.pump(const Duration(milliseconds: 850));
      expect(scale(), greaterThan(1.12));
      expect(find.text('Report timeline'), findsNothing);
      expect(selected('in_progress'), isTrue);
      expect(
        tester.getCenter(stage('new')).dy,
        tester.getCenter(stage('completed')).dy,
      );
      revision++;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(selected('cancelled'), isTrue);
      expect(stage('accepted'), findsOneWidget);
      expect(stage('in_progress'), findsNothing);
      expect(stage('completed'), findsNothing);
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

  testWidgets('Forum ranks discussions by engagement within the time filter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 940);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now().toUtc();
    Data thread(int id, String title, int age, int likes) => {
      'id': id,
      'title': title,
      'name': 'Resident',
      'author': 3,
      'body': 'Community update',
      'topic': 'General',
      'created_at': now.subtract(Duration(days: age)).toIso8601String(),
      'likes': likes,
      'liked': 0,
    };
    final api = ResidentApi(
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': true,
            'data': switch (request.url.path) {
              '/api/v1/catalogue' => {'categories': [], 'zones': []},
              '/api/v1/forum' => [
                thread(3, 'Recent notice', 0, 1),
                thread(2, 'Older discussion', 40, 2),
                {'id': 4, 'parent': 2},
                {'id': 5, 'parent': 2},
              ],
              _ => [],
            },
          }),
          200,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Home(
          api,
          {'id': 5, 'name': 'Resident'},
          () async {},
          useDeviceServices: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Forum'));
    await tester.pumpAndSettle();
    final recent = find.text('Recent notice');
    final older = find.text('Older discussion');
    expect(tester.getTopLeft(recent).dy, lessThan(tester.getTopLeft(older).dy));
    await tester.tap(find.text('Hot'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(older).dy, lessThan(tester.getTopLeft(recent).dy));
    await tester.tap(find.byTooltip('Filter discussions by time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(older, findsNothing);
    expect(recent, findsOneWidget);
  });
}
