import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/telephone_session_service.dart';

void main() {
  test('call photos sent with a localhost host point at the real server', () {
    final item = TelephoneSessionService.parseVideoSessionListItem({
      'id': 'room-1',
      'channel_type': 'video',
      'talent': {
        'account_id': 'talent-1',
        'display_name': 'Rina',
        'avatar_url': 'http://localhost:3000/uploads/talent/rina.jpg',
      },
    });

    expect(item, isNotNull);
    expect(item!.counterpartAvatarUrl, endsWith('/uploads/talent/rina.jpg'));
    expect(item.counterpartAvatarUrl, isNot(contains('localhost')));
  });
}
