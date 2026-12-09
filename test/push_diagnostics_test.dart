import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/push_diagnostics.dart';

void main() {
  test('reads the pushes the Android code noted, newest first', () {
    final entries = PushLogEntry.listFromJson(
      '[{"at":1765000000000,"type":"telephone_ringing",'
      '"outcome":"berdering","app_visible":false},'
      '{"at":1764999990000,"type":"chat_message_created",'
      '"outcome":"notifikasi ditampilkan","app_visible":false},'
      '{"at":1764999980000,"type":"meet_booking_created",'
      '"outcome":"x","app_visible":true}]',
    );
    expect(entries.map((entry) => entry.label), [
      'Panggilan suara',
      'Pesan chat',
      'Booking / meeting',
    ]);
    expect(entries.first.outcome, 'berdering');
    expect(entries.first.appVisible, isFalse);
  });

  test('a broken or empty log reads as no pushes', () {
    expect(PushLogEntry.listFromJson(null), isEmpty);
    expect(PushLogEntry.listFromJson('not json'), isEmpty);
    expect(PushLogEntry.listFromJson('{}'), isEmpty);
  });
}
