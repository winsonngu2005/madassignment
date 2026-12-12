import 'package:community_service_app/live/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  test('Resident client submits and retrieves a private report', () async {
    final api = ResidentApi();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final user = await api.call(
      '/auth/register',
      data: {
        'email': 'qa$id@example.test',
        'password': 'QA-$id',
        'name': 'QA Resident',
      },
    );
    api.token = user['token'];
    final catalogue = await api.call('/catalogue');
    expect(catalogue['categories'].length, 8);
    final progress = <double>[];
    final result = await api.call(
      '/tickets',
      data: {
        'title': 'Resident app $id',
        'zone': 'A',
        'category_id': 1,
        'priority': 'normal',
        'location_desc': 'Corridor',
      },
      photos: [XFile('admin/public/images/myhanns-heart.png')],
      nonce: id,
      onUpload: progress.add,
    );
    expect(progress.last, 1.0);
    expect(progress, orderedEquals(progress.toList()..sort()));
    final tickets = await api.list('/tickets');
    expect(tickets.single['ticket_no'], result['ticket']['ticket_no']);
    expect(tickets.single['photo_urls'].length, 1);
    await api.call(
      '/tickets/${tickets.single['id']}/cancel',
      data: {'reason': 'QA complete'},
    );
    await api.call('/auth/logout', data: {});
    api.client.close();
  }, skip: origin != 'http://127.0.0.1:18129');
}
