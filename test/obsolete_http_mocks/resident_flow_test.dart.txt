import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:community_service_app/live/api.dart';
import 'package:community_service_app/live/resident.dart';

void main() {
  testWidgets('Resident screens and dialogs with a populated account', (
    tester,
  ) async {
    final output = Platform.environment['HANNS_SHOTS'];
    if (output != null) {
      final dir =
          "${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts";
      for (final entry in {
        'Roboto': [
          'roboto-regular.ttf',
          'roboto-medium.ttf',
          'roboto-bold.ttf',
        ],
        'MaterialIcons': ['MaterialIcons-Regular.otf'],
      }.entries) {
        final loader = FontLoader(entry.key);
        for (final file in entry.value) {
          loader.addFont(
            Future.value(
              ByteData.sublistView(File('$dir/$file').readAsBytesSync()),
            ),
          );
        }
        await loader.load();
      }
    }
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    const date = '2026-12-12T01:15:00Z';
    final Data ticket = {
      'id': 8,
      'ticket_no': 'CS-20261212-8DA2',
      'title': 'Flickering corridor light',
      'status': 'in_progress',
      'category_name': 'Lighting',
      'zone': 'A',
      'location_desc': 'Level 3, near the lift',
      'priority': 'normal',
      'photo_urls': [],
      'created_at': date,
      'version': 1,
    };
    Data? profilePatch, forumReport, postedDiscussion;
    final attempts = <String?>[];
    final api = ResidentApi(
      client: MockClient((req) async {
        if (req.method == 'POST' && req.url.path.endsWith('/tickets')) {
          attempts.add(req.headers['Idempotency-Key']);
          if (attempts.length == 1) {
            return http.Response(
              jsonEncode({'success': false, 'message': 'Temporary outage'}),
              503,
            );
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'ticket': ticket},
            }),
            200,
          );
        }
        if (req.url.path.endsWith('/me') && req.method == 'PATCH') {
          profilePatch = jsonDecode(req.body);
        }
        if (req.url.path.endsWith('/forum/2/report')) {
          forumReport = jsonDecode(req.body);
        }
        if (req.url.path.endsWith('/forum') && req.method == 'POST') {
          postedDiscussion = jsonDecode(req.body);
        }
        if (req.url.path.endsWith('/forum/2/reply')) {
          expect(jsonDecode(req.body)['body'], 'Count me in!');
        }
        final Object result = switch (req.url.path.substring(7)) {
          '/me' => {
            'id': 1,
            'name': 'New name',
            'email': 'resident@gmail.com',
            'alerts': true,
          },
          '/auth/login' => {
            'id': 1,
            'name': 'Jia Ying',
            'email': 'resident@gmail.com',
            'alerts': true,
            'token': 'test',
          },
          '/catalogue' => {
            'categories': [
              for (final (i, n) in [
                'Lighting',
                'Garbage Collection',
                'Public Facility',
                'Noise Disturbance',
                'Leak / Plumbing & Electrical',
                'Cleaning',
                'Masonry / Odd-job',
                'Others',
              ].indexed)
                {'id': i + 1, 'name': n},
            ],
            'zones': ['A', 'B'],
          },
          '/tickets' => [ticket],
          '/tickets/8' => {
            'ticket': ticket,
            'logs': [
              {
                'note': 'Work started',
                'created_at': date,
                'photo_urls': [],
                'to_status': 'in_progress',
              },
            ],
          },
          '/announcements' => [
            {
              'title': 'Lift maintenance',
              'body': 'Lift B will be serviced on Friday from 10 am to noon.',
              'created_at': date,
            },
          ],
          '/notifications' => [
            {
              'id': 1,
              'seen': 0,
              'message': 'Work started on your report',
              'created_at': date,
              'ticket_id': 8,
            },
          ],
          '/forum' => [
            {
              'id': 3,
              'parent': 2,
              'name': 'Amir',
              'author': 3,
              'body': 'I can bring gardening gloves.',
              'created_at': date,
            },
            {
              'id': 2,
              'name': 'Mei Lin',
              'author': 2,
              'topic': 'General',
              'title': 'Weekend clean-up',
              'body': 'Join us at the garden this Saturday at 9 am.',
              'created_at': date,
              'likes': 3,
              'liked': 0,
            },
          ],
          '/changes' => 'a',
          _ => [],
        };
        return http.Response(
          jsonEncode({'success': true, 'data': result}),
          200,
        );
      }),
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: CommunityServiceApp(client: api, restore: false),
      ),
    );
    Future<void> settleWithStagePulse() async {
      final pulse = find.byKey(const ValueKey('current-stage-pulse'));
      var pulseFrames = 0;
      for (var frame = 0; frame < 70; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (!tester.binding.hasScheduledFrame) return;
        pulseFrames = pulse.evaluate().isEmpty ? 0 : pulseFrames + 1;
        if (pulseFrames >= 6) return;
      }
      fail('The screen did not settle.');
    }

    Future<void> shot(String name, {bool settle = true}) async {
      if (settle) await settleWithStagePulse();
      expect(tester.takeException(), isNull);
      if (output == null) return;
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$output-$name.png').writeAsBytesSync(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    Future<void> tap(String s) async {
      final destination = find.byTooltip(s);
      final f =
          const ['Home', 'My reports', 'Report', 'Forum'].contains(s) &&
              destination.evaluate().isNotEmpty
          ? destination.last
          : find.text(s).last;
      await tester.ensureVisible(f);
      await tester.tap(f);
      await settleWithStagePulse();
    }

    if (output != null) {
      final context = tester.element(find.byType(SignIn));
      await tester.runAsync(() async {
        await Future.wait([
          precacheImage(const AssetImage(brand), context),
          precacheImage(const AssetImage(signInPhoto), context),
          precacheImage(const AssetImage(communityCourtyard), context),
        ]);
      });
      await tester.pump();
    }
    await shot('login');
    await tap('Create account');
    await shot('register');
    await tap('Back to sign in');
    await tester.enterText(
      find.byType(TextFormField).first,
      'resident@gmail.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'password123');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.byType(BrandLoader), findsOneWidget);
    await shot('welcome', settle: false);
    await shot('home');
    await tap('My reports');
    await shot('reports');
    await tap('Flickering corridor light');
    await shot('detail');
    await tester.pageBack();
    await tester.pumpAndSettle();
    ticket['status'] = 'accepted';
    await tap('Flickering corridor light');
    await tap('Cancel report');
    await shot('cancel');
    await tester.tap(find.byTooltip('Close dialog'));
    await settleWithStagePulse();
    expect(find.text('Reason for cancellation'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    ticket['status'] = 'completed';
    ticket['acceptance_status'] = 'awaiting_acceptance';
    ticket['acceptance_due_at'] = date;
    await tap('Flickering corridor light');
    await shot('repair');
    await tap('Request rework');
    await shot('rework');
    await tester.tap(find.byTooltip('Close dialog'));
    await settleWithStagePulse();
    await tester.pageBack();
    await tester.pumpAndSettle();
    ticket['acceptance_status'] = 'accepted';
    await tap('Flickering corridor light');
    await tester.tap(find.byTooltip('4 stars'));
    await shot('rating');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Report');
    await shot('report');
    await tap('Lighting');
    await tap('Continue');
    await shot('location');
    await tester.enterText(find.byType(TextFormField).first, 'Light');
    await tester.pumpAndSettle();
    final focusedTitle = tester
        .widget<EditableText>(find.byType(EditableText).first)
        .focusNode;
    expect(focusedTitle.hasFocus, isTrue);
    addTearDown(tester.view.resetViewInsets);
    tester.view.physicalSize = const Size(844, 390);
    tester.view.viewInsets = const FakeViewPadding(bottom: 245);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Light'), findsOneWidget);
    expect(
      focusedTitle,
      same(
        tester.widget<EditableText>(find.byType(EditableText).first).focusNode,
      ),
    );
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isTrue,
    );
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'Water near the lift',
    );
    await tap('Zone A');
    await tester.enterText(find.byType(TextFormField).at(1), 'Lobby');
    await tap('Continue');
    await shot('review');
    await tap('Submit report');
    await shot('failure');
    expect(find.text('Submission not confirmed'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Waiting for confirmation'), findsOneWidget);
    await shot('sending', settle: false);
    await shot('success');
    expect(attempts.first, isNotNull);
    expect(attempts.last, attempts.first);
    expect(attempts, hasLength(2));
    await tap('View report');
    expect(find.text('Report details'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Forum');
    await shot('forum');
    final forumSearch = find.widgetWithText(
      TextFormField,
      'Search discussions',
    );
    await tester.enterText(forumSearch, 'GARDEN');
    await tester.pumpAndSettle();
    expect(find.text('Weekend clean-up'), findsOneWidget);
    await tap('Safety');
    expect(find.text('Weekend clean-up'), findsNothing);
    expect(
      find.text('No discussions match your search or filters.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Weekend clean-up'), findsNothing);
    await tap('Reset filters');
    expect(find.text('Weekend clean-up'), findsOneWidget);
    final sendDiscussion = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Post discussion',
    );
    final messageField = find.widgetWithText(TextFormField, 'Message');
    expect(find.text('Share something…'), findsOneWidget);
    expect(tester.widget<IconButton>(sendDiscussion).onPressed, isNull);
    expect(messageField, findsNothing);
    expect(find.text('I can bring gardening gloves.'), findsNothing);
    final replyCount = find.descendant(
      of: find.byTooltip('View replies'),
      matching: find.text('1'),
    );
    expect(replyCount, findsOneWidget);
    await tap('Weekend clean-up');
    expect(find.text('1 reply'), findsOneWidget);
    expect(find.text('I can bring gardening gloves.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Count me in!');
    await shot('reply');
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pumpAndSettle();
    await shot('keyboard');
    await tester.tap(find.byTooltip('Send reply'));
    await tester.pumpAndSettle();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send reply'), findsNothing);
    await tester.tap(find.byTooltip('Report message'));
    await tester.pumpAndSettle();
    await shot('flag');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Send report'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Choose report category'));
    await tester.pumpAndSettle();
    await tap('Spam');
    await tester.enterText(
      find.byType(TextFormField).last,
      'Repeated advertisement',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send report'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Choose report category'), findsNothing);
    expect(forumReport, {
      'category': 'spam',
      'description': 'Repeated advertisement',
    });
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Share something…'),
      'Neighbourhood event',
    );
    await tester.pump();
    final reveal = find.byKey(const ValueKey('discussion-message-reveal'));
    expect(tester.getSize(reveal).height, 0);
    await tester.pump(const Duration(milliseconds: 100));
    final expandingHeight = tester.getSize(reveal).height;
    await tester.pumpAndSettle();
    expect(expandingHeight, greaterThan(0));
    expect(tester.getSize(reveal).height, greaterThan(expandingHeight));
    expect(tester.widget<IconButton>(sendDiscussion).onPressed, isNull);
    final composer = find
        .ancestor(of: reveal, matching: find.byType(Card))
        .first;
    Finder category(String name) =>
        find.descendant(of: composer, matching: find.text(name));
    await tester.tap(category('General'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(category('Safety'));
    await tester.pumpAndSettle();
    expect(category('Safety'), findsOneWidget);
    await tester.enterText(messageField, 'Community garden');
    await shot('composer');
    await tester.tap(sendDiscussion);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1150));
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('Discussion posted'), findsOneWidget);
    expect(postedDiscussion, {
      'title': 'Neighbourhood event',
      'body': 'Community garden',
      'topic': 'Safety',
    });
    expect(messageField, findsNothing);
    expect(category('General'), findsOneWidget);
    await shot('toast', settle: false);
    await tester.pumpAndSettle();
    expect(find.text('Profile'), findsNothing);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    await shot('profile');
    expect(find.text('Save profile'), findsNothing);
    await tap('Edit profile');
    await shot('edit');
    await tap('Change password');
    await shot('password');
    await tester.enterText(find.byType(TextFormField).at(2), 'current123');
    await tester.enterText(find.byType(TextFormField).at(3), 'newpassword');
    await tap('Change password');
    await tester.enterText(find.byType(TextFormField).first, 'New name');
    await tap('Save profile');
    expect(find.text('Share something…'), findsOneWidget);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('New name'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(profilePatch, {'name': 'New name', 'phone': '', 'alerts': true});
    await tester.tap(find.byTooltip('Inbox'));
    await shot('inbox');
    await tap('Forum');
    await tester.tap(find.byTooltip('View replies'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Draft reply');
    tester.view.physicalSize = const Size(844, 390);
    tester.view.viewInsets = const FakeViewPadding(bottom: 245);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Draft reply'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .focusNode
          .hasFocus,
      isTrue,
    );
    tester.view.resetViewInsets();
    await tester.pumpWidget(const SizedBox());
    api.client.close();
  });
}
