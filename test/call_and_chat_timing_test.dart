import 'package:flutter_test/flutter_test.dart';
import 'package:kongja/core/services/chat_room_clock.dart';
import 'package:kongja/core/services/native_call_service.dart';
import 'package:kongja/screens/shared/call_chrome.dart';

void main() {
  group('ChatRoomClock', () {
    Map<String, Object?> room(num remaining) => {
      'status': 'confirmed',
      'is_active_now': true,
      'chat_remaining_seconds': remaining,
      // A wrong ends_at proves it is not used when the seconds are sent.
      'ends_at': '2000-01-01T00:00:00Z',
    };

    test('two phones with clocks 7 minutes apart end together', () {
      final serverMoment = DateTime.utc(2026, 12, 5, 10);
      // The user's phone runs 7 minutes fast; the talent's is right.
      final userNow = serverMoment.add(const Duration(minutes: 7));
      final talentNow = serverMoment;

      final user = ChatRoomClock.fromRoom(room(600), receivedAt: userNow)!;
      final talent = ChatRoomClock.fromRoom(room(600), receivedAt: talentNow)!;

      final later = const Duration(minutes: 9, seconds: 59);
      expect(user.remainingSeconds(userNow.add(later)), 1);
      expect(talent.remainingSeconds(talentNow.add(later)), 1);
      expect(user.hasEnded(userNow.add(const Duration(minutes: 10))), isTrue);
      expect(
        talent.hasEnded(talentNow.add(const Duration(minutes: 10))),
        isTrue,
      );
    });

    test('older servers: ends_at corrected by the clock difference', () {
      final phoneNow = DateTime.utc(2026, 12, 5, 10, 5); // 5 min fast
      final clock = ChatRoomClock.fromRoom({
        'status': 'confirmed',
        'is_active_now': true,
        'server_time': '2026-12-05T10:00:00Z',
        'ends_at': '2026-12-05T11:00:00Z',
      }, receivedAt: phoneNow)!;
      expect(clock.remainingSeconds(phoneNow), 3600);
    });

    test('waiting for the talent: no time runs and nothing ends', () {
      final clock = ChatRoomClock.fromRoom({
        'status': 'pending',
        'is_active_now': false,
      }, receivedAt: DateTime.now())!;
      expect(clock.isWaitingForTalent, isTrue);
      expect(clock.remainingSeconds(DateTime.now()), isNull);
      expect(clock.hasEnded(DateTime.now()), isFalse);
    });

    test('a refresh does not make the countdown jump by network delay', () {
      final now = DateTime(2026, 12, 5, 10);
      final first = ChatRoomClock.fromRoom(room(3000), receivedAt: now)!;
      final refreshed = ChatRoomClock.fromRoom(
        room(2997),
        receivedAt: now.add(const Duration(milliseconds: 3800)),
      )!.settle(first);
      expect(refreshed.endsAtLocal, first.endsAtLocal);

      final extended = ChatRoomClock.fromRoom(
        room(6600),
        receivedAt: now.add(const Duration(seconds: 4)),
      )!.settle(first);
      expect(
        extended.remainingSeconds(now.add(const Duration(seconds: 4))),
        6600,
      );
    });

    test('format', () {
      expect(ChatRoomClock.format(3599), '00:59:59');
      expect(ChatRoomClock.format(-3), '00:00:00');
    });
  });

  group('CallChrome', () {
    test('hides after 5 seconds and a tap brings it back', () {
      var now = DateTime(2026, 12, 5, 10);
      final chrome = CallChrome(clock: () => now);
      expect(chrome.isHidden(canHide: true), isFalse);
      now = now.add(const Duration(seconds: 4));
      chrome.touched(canHide: true);
      now = now.add(const Duration(seconds: 4));
      expect(chrome.isHidden(canHide: true), isFalse, reason: 'touch resets');
      now = now.add(const Duration(seconds: 1));
      expect(chrome.isHidden(canHide: true), isTrue);

      // The touch of the tap that shows it again must not count first.
      chrome.touched(canHide: true);
      chrome.tapped(canHide: true);
      expect(chrome.isHidden(canHide: true), isFalse);
      chrome.tapped(canHide: true);
      expect(chrome.isHidden(canHide: true), isTrue);
    });

    test('stays visible while the call is not running', () {
      var now = DateTime(2026, 12, 5, 10);
      final chrome = CallChrome(clock: () => now);
      now = now.add(const Duration(minutes: 1));
      chrome.tapped(canHide: false);
      expect(chrome.isHidden(canHide: false), isFalse);
      // The 5 seconds start when the call starts, not before.
      expect(chrome.isHidden(canHide: true), isFalse);
    });
  });

  group('NativeIncomingCall.fromPush', () {
    final now = DateTime.utc(2026, 12, 5, 10);

    test('reads the caller sent as JSON text and the ring time', () {
      final call = NativeIncomingCall.fromPush({
        'type': 'video_ringing',
        'room_id': 'room-1',
        'caller': '{"display_name":"Rina","avatar_url":"http://x/a.png"}',
        'ring_expires_at': '2026-12-05T10:00:30Z',
      }, now: now)!;
      expect(call.isVideo, isTrue);
      expect(call.callerName, 'Rina');
      expect(call.callerAvatar, 'http://x/a.png');
      expect(call.ringFor, const Duration(seconds: 30));
    });

    test('ignores other pushes and rings that are already over', () {
      expect(
        NativeIncomingCall.fromPush({'type': 'chat_message_created'}),
        isNull,
      );
      expect(
        NativeIncomingCall.fromPush({
          'type': 'telephone_ringing',
          'room_id': 'room-1',
          'ring_expires_at': '2026-12-05T09:59:00Z',
        }, now: now),
        isNull,
      );
    });
  });
}
