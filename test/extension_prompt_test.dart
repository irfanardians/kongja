import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/session_extension.dart';
import 'package:kongja/screens/shared/extension_prompt.dart';

void main() {
  test('the activity and the room screens agree on the request key', () {
    const requestedAt = '2026-12-10T07:15:30.123Z';
    final fromRoom = SessionExtensionRequest.fromJson({
      'status': 'pending',
      'coin_amount': 5,
      'requested_at': requestedAt,
      'remaining_seconds': 120,
    })!;

    expect(ExtensionPrompt.keyFor(requestedAt), fromRoom.key);
  });

  test('each request is asked about once, wherever it is seen first', () {
    final key = ExtensionPrompt.keyFor('2026-12-10T08:00:00.000Z');

    expect(ExtensionPrompt.markAsked('room-1', key), isTrue);
    expect(ExtensionPrompt.markAsked('room-1', key), isFalse);
    // Another room, or a new request in the same room, is asked again.
    expect(ExtensionPrompt.markAsked('room-2', key), isTrue);
    expect(
      ExtensionPrompt.markAsked(
        'room-1',
        ExtensionPrompt.keyFor('2026-12-10T08:30:00.000Z'),
      ),
      isTrue,
    );
  });
}
