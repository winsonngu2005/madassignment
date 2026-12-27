import 'dart:convert';

import 'package:community_service_app/live/api.dart';
import 'package:community_service_app/live/dashboard.dart';
import 'package:community_service_app/live/offline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Outbox extends ResidentOfflineStore {
  _Outbox() : super(4);

  final reports = [
    QueuedReport({
      'nonce': 'offline-report-1',
      'payload': '{"title":"Hall light","zone":"A"}',
      'photos': '[]',
    }),
  ];

  @override
  Future<List<QueuedReport>> pending() async => [...reports];

  @override
  Future<void> remove(QueuedReport report) async => reports.remove(report);
}

void main() {
  test(
    'Retries the same submission and removes it only after confirmation',
    () async {
      var connected = false;
      final attempts = <String?>[];
      final api = ResidentApi(
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/tickets');
          expect(request.body, contains('Hall light'));
          attempts.add(request.headers['idempotency-key']);
          if (!connected) throw http.ClientException('Offline');
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'ticket': {'id': 36, 'ticket_no': 'CS-36'},
              },
            }),
            200,
          );
        }),
      )..token = 'resident-session';
      final store = _Outbox();
      final dashboard = ResidentDashboard(api, store);
      addTearDown(dashboard.close);
      await dashboard.updateQueue();

      expect(await dashboard.sync(), isFalse);
      expect(dashboard.state.queued.single.nonce, 'offline-report-1');
      connected = true;
      expect(await dashboard.sync(), isTrue);
      expect(dashboard.state.queued, isEmpty);
      expect(await dashboard.sync(), isFalse);
      expect(attempts, ['offline-report-1', 'offline-report-1']);
    },
  );
}
